import 'package:clock/clock.dart';
import '../../../../core/domain/value_objects/cycle_schedule.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/network/google_auth_config.dart';
import '../../../../core/errors/failures.dart';
import '../../domain/entities/account_deletion_preview.dart';
import '../../domain/entities/user_profile.dart';
import '../../domain/entities/house.dart';
import '../../domain/entities/house_member_info.dart';
import 'auth_datasource.dart';
import 'auth_error_messages.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import '../../../../core/offline/offline_snapshot.dart';
import '../../../legal/legal_texts.dart';

class SupabaseAuthDataSource implements AuthDataSource {
  final SupabaseClient _client;
  final FlutterSecureStorage _storage;
  final _authStateController = StreamController<UserProfile?>.broadcast();
  final _houseStateController = StreamController<House?>.broadcast();

  UserProfile? _currentUser;
  House? _currentHouse;
  bool _isDemoMode = false;
  bool _isRestoringSession = false;

  /// Segura os avisos de sessão do Supabase enquanto uma operação abre ou
  /// renova a sessão por conta própria: a do código de redefinição só vale
  /// depois da senha nova, e a conferência da senha atual não deve recarregar
  /// perfil e casa.
  bool _holdAuthEvents = false;

  SupabaseAuthDataSource(
    this._client, {
    FlutterSecureStorage? storage,
  }) : _storage = storage ?? const FlutterSecureStorage() {
    _initAuthStateListener();
  }

  void _initAuthStateListener() {
    _client.auth.onAuthStateChange.listen((data) async {
      if (_holdAuthEvents) return;
      final user = data.session?.user;
      if (user == null) {
        _currentUser = null;
        _currentHouse = null;
        _authStateController.add(null);
        _houseStateController.add(null);
      } else {
        await _loadProfileAndHouse(user);
      }
    });

    final initialUser = _client.auth.currentUser;
    if (initialUser != null) {
      // Sessão salva: só avisa quem escuta depois que perfil e casa chegarem
      _isRestoringSession = true;
      unawaited(_restoreSavedSession(initialUser));
    }
  }

  /// Abre o app com a sessão guardada no aparelho.
  ///
  /// Sem internet a sessão continua valendo: o Supabase só a apaga quando o
  /// servidor recusa o token, nunca por falta de rede. Mas, com o token de
  /// acesso vencido (app fechado há mais de uma hora), cada leitura espera a
  /// renovação falhar antes de cair na cópia local, e antes o limite de tempo
  /// estourava com o usuário ainda vazio: o app avisava "deslogado" e abria o
  /// login. Agora, se a rede não responde a tempo, perfil e casa saem da cópia
  /// local; a carga pela rede segue e atualiza tudo quando a internet voltar.
  Future<void> _restoreSavedSession(User user) async {
    try {
      await _loadProfileAndHouse(user).timeout(_restoreTimeout);
    } catch (_) {
      // Tempo esgotado ou falha: completa com a cópia local abaixo
    }
    if ((_currentUser == null || _currentHouse == null) &&
        _client.auth.currentUser?.id == user.id) {
      try {
        await OfflineSnapshot.instance.cacheOnly(() => _loadProfileAndHouse(user));
      } catch (_) {}
    }
    _isRestoringSession = false;
    _authStateController.add(_currentUser);
  }

  static const _restoreTimeout = Duration(seconds: 6);

  Future<void> _loadProfileAndHouse(User user) async {
    try {
      // Sem rede, perfil e casa vêm da cópia local (abre direto na casa)
      final profileRow = await OfflineSnapshot.instance.row(
        'profile',
        () async => await _client.from('profiles').select().eq('id', user.id).maybeSingle(),
      );

      final fullName = (profileRow != null && profileRow['full_name'] != null)
          ? profileRow['full_name'] as String
          : (user.userMetadata?['full_name'] as String? ??
                user.email ??
                'Usuário');

      var termsVersion = profileRow?['terms_version'] as String?;
      // Cadastro feito com a caixa de aceite marcada: grava o aceite na primeira entrada
      if (profileRow != null &&
          !OfflineSnapshot.instance.isCacheOnly &&
          termsVersion != kLegalVersion &&
          user.userMetadata?['terms_version'] == kLegalVersion) {
        try {
          await _client.rpc('accept_terms', params: {'p_version': kLegalVersion});
          termsVersion = kLegalVersion;
        } catch (_) {}
      }
      final aiConsentRaw = profileRow?['ai_consent_at'] as String?;

      _currentUser = UserProfile(
        id: user.id,
        email: user.email ?? '',
        fullName: fullName,
        avatarUrl: profileRow?['avatar_url'] as String?,
        phone: profileRow?['phone'] as String?,
        pixKey: profileRow?['pix_key'] as String?,
        termsVersion: termsVersion,
        aiConsentAt: aiConsentRaw == null ? null : DateTime.tryParse(aiConsentRaw)?.toLocal(),
        legalStatusKnown: profileRow != null,
      );
      _authStateController.add(_currentUser);

      final houses = await getUserHouses();
      if (houses.isNotEmpty) {
        _currentHouse = await _resolveActiveHouse(houses, user.id);
        _houseStateController.add(_currentHouse);
      } else {
        _currentHouse = null;
        _houseStateController.add(null);
      }
    } catch (_) {
      _currentUser = UserProfile(
        id: user.id,
        email: user.email ?? '',
        fullName:
            user.userMetadata?['full_name'] as String? ??
            user.email ??
            'Usuário',
      );
      _authStateController.add(_currentUser);
    }
  }

  Future<House?> _resolveActiveHouse(List<House> houses, String userId) async {
    if (houses.isEmpty) return null;
    try {
      final savedId = await _storage.read(key: 'last_selected_house_id_$userId');
      if (savedId != null) {
        final match = houses.where((h) => h.id == savedId).firstOrNull;
        if (match != null) return match;
      }
    } catch (_) {}
    return houses.first;
  }

  @override
  Stream<UserProfile?> get authStateChanges => _authStateController.stream;

  @override
  Stream<House?> get houseChanges => _houseStateController.stream;

  @override
  UserProfile? get currentUser => _currentUser;

  @override
  House? get currentHouse => _currentHouse;

  @override
  bool get isDemoMode => _isDemoMode;

  @override
  bool get isRestoringSession => _isRestoringSession;

  @override
  Future<UserProfile> signInWithEmailPassword(
    String email,
    String password,
  ) async {
    _isDemoMode = false;
    try {
      final res = await _client.auth.signInWithPassword(
        email: email.trim(),
        password: password,
      );

      final user = res.user;
      if (user == null) {
        throw const AuthFailure(
          'Falha na autenticação: usuário não encontrado.',
        );
      }

      await _loadProfileAndHouse(user);
      return _currentUser ??
          UserProfile(id: user.id, email: user.email ?? '', fullName: email);
    } on AuthException catch (e) {
      if (e.code == 'email_not_confirmed') {
        throw EmailNotConfirmedFailure(email.trim());
      }
      throw AuthFailure(authErrorMessage(e));
    } catch (e) {
      if (e is Failure) rethrow;
      throw AuthFailure('Erro ao fazer login: $e');
    }
  }

  @override
  Future<UserProfile?> signUpWithEmailPassword({
    required String email,
    required String password,
    required String fullName,
  }) async {
    _isDemoMode = false;
    try {
      // O perfil e o status da conta são criados pelo gatilho handle_new_user
      final res = await _client.auth.signUp(
        email: email.trim(),
        password: password,
        // A tela só cadastra com a caixa dos Termos marcada (gravada na primeira entrada)
        data: {'full_name': fullName.trim(), 'terms_version': kLegalVersion},
      );

      final user = res.user;
      if (user == null) {
        throw const AuthFailure('Falha ao criar conta: tente novamente.');
      }

      if (res.session == null) {
        // Com a confirmação ligada, um e-mail já cadastrado volta como usuário
        // sem identidades (o Supabase não diz que o e-mail existe)
        if (user.identities != null && user.identities!.isEmpty) {
          throw const AuthFailure(
            'Este e-mail já tem uma conta. Entre com sua senha.',
          );
        }
        // Conta criada: falta confirmar o e-mail com o código enviado
        return null;
      }

      await _loadProfileAndHouse(user);
      return _currentUser ??
          UserProfile(id: user.id, email: user.email ?? '', fullName: fullName);
    } on AuthException catch (e) {
      throw AuthFailure(authErrorMessage(e));
    } catch (e) {
      if (e is Failure) rethrow;
      throw AuthFailure('Erro ao cadastrar usuário: $e');
    }
  }

  @override
  Future<UserProfile> verifySignUpCode({
    required String email,
    required String code,
  }) async {
    try {
      final res = await _client.auth.verifyOTP(
        email: email.trim(),
        token: code.trim(),
        type: OtpType.signup,
      );
      final user = res.user;
      if (user == null) {
        throw const AuthFailure('Código inválido ou expirado. Peça um novo.');
      }
      await _loadProfileAndHouse(user);
      return _currentUser ??
          UserProfile(id: user.id, email: user.email ?? '', fullName: email);
    } on AuthException catch (e) {
      throw AuthFailure(authErrorMessage(e));
    } catch (e) {
      if (e is Failure) rethrow;
      throw AuthFailure('Erro ao confirmar o e-mail: $e');
    }
  }

  @override
  Future<void> resendSignUpCode(String email) async {
    try {
      await _client.auth.resend(type: OtpType.signup, email: email.trim());
    } on AuthException catch (e) {
      throw AuthFailure(authErrorMessage(e));
    } catch (e) {
      throw AuthFailure('Erro ao reenviar o código: $e');
    }
  }

  @override
  Future<void> requestPasswordReset(String email) async {
    try {
      await _client.auth.resetPasswordForEmail(email.trim());
    } on AuthException catch (e) {
      throw AuthFailure(authErrorMessage(e));
    } catch (e) {
      throw AuthFailure('Erro ao enviar o código: $e');
    }
  }

  @override
  Future<UserProfile> resetPasswordWithCode({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    _isDemoMode = false;
    _holdAuthEvents = true;
    try {
      final res = await _client.auth.verifyOTP(
        email: email.trim(),
        token: code.trim(),
        type: OtpType.recovery,
      );
      final user = res.user;
      if (user == null) {
        throw const AuthFailure('Código inválido ou expirado. Peça um novo.');
      }

      try {
        await _client.auth.updateUser(UserAttributes(password: newPassword));
      } on AuthException catch (e) {
        // Mesma senha de antes: a pessoa já a conhece, então só entra
        if (e.code != 'same_password') {
          // O código já foi gasto: fecha a sessão para não entrar sem a senha nova
          await _client.auth.signOut();
          throw AuthFailure(
            '${authErrorMessage(e)} Peça um novo código para tentar de novo.',
          );
        }
      }

      _holdAuthEvents = false;
      await _loadProfileAndHouse(user);
      return _currentUser ??
          UserProfile(id: user.id, email: user.email ?? '', fullName: email);
    } on AuthException catch (e) {
      throw AuthFailure(authErrorMessage(e));
    } catch (e) {
      if (e is Failure) rethrow;
      throw AuthFailure('Erro ao redefinir a senha: $e');
    } finally {
      _holdAuthEvents = false;
    }
  }

  @override
  String? get pendingEmailChange {
    final pending = _client.auth.currentUser?.newEmail;
    return (pending == null || pending.isEmpty) ? null : pending;
  }

  @override
  List<String> get signInProviders {
    final identities = _client.auth.currentUser?.identities ?? const [];
    final providers = identities.map((i) => i.provider).toSet().toList();
    return providers.isEmpty ? const ['email'] : providers;
  }

  @override
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final email = _client.auth.currentUser?.email;
    if (email == null) throw const AuthFailure('Usuário não autenticado.');

    _holdAuthEvents = true;
    try {
      // Confere a senha atual (o Supabase não exige isso por padrão)
      try {
        await _client.auth.signInWithPassword(
          email: email,
          password: currentPassword,
        );
      } on AuthException catch (e) {
        if (e.code == 'invalid_credentials' ||
            e.message.toLowerCase().contains('invalid login credentials')) {
          throw const AuthFailure('Senha atual incorreta.');
        }
        rethrow;
      }
      await _client.auth.updateUser(
        UserAttributes(password: newPassword, currentPassword: currentPassword),
      );
    } on AuthException catch (e) {
      throw AuthFailure(authErrorMessage(e));
    } catch (e) {
      if (e is Failure) rethrow;
      throw AuthFailure('Erro ao trocar a senha: $e');
    } finally {
      _holdAuthEvents = false;
    }
  }

  @override
  Future<void> requestEmailChange(String newEmail) async {
    final trimmed = newEmail.trim();
    final current = _client.auth.currentUser?.email ?? '';
    if (trimmed.toLowerCase() == current.toLowerCase()) {
      throw const AuthFailure('Este já é o seu e-mail de acesso.');
    }
    try {
      await _client.auth.updateUser(UserAttributes(email: trimmed));
    } on AuthException catch (e) {
      throw AuthFailure(authErrorMessage(e));
    } catch (e) {
      throw AuthFailure('Erro ao pedir a troca do e-mail: $e');
    }
  }

  @override
  Future<bool> confirmEmailChange({
    required String email,
    required String code,
  }) async {
    try {
      final res = await _client.auth.verifyOTP(
        email: email.trim(),
        token: code.trim(),
        type: OtpType.emailChange,
      );
      // Troca segura: o primeiro código aceito ainda não devolve sessão
      if (res.session == null) return false;

      final user = res.user ?? _client.auth.currentUser;
      final newEmail = user?.email;
      if (user != null && newEmail != null) {
        // O gatilho da migration 0071 também faz isso; aqui é para já aparecer
        try {
          await _client
              .from('profiles')
              .update({'email': newEmail})
              .eq('id', user.id);
        } catch (_) {}
        _currentUser = _currentUser?.copyWith(email: newEmail);
        _authStateController.add(_currentUser);
      }
      return true;
    } on AuthException catch (e) {
      throw AuthFailure(authErrorMessage(e));
    } catch (e) {
      if (e is Failure) rethrow;
      throw AuthFailure('Erro ao confirmar o novo e-mail: $e');
    }
  }

  bool _googleInitialized = false;

  @override
  Future<UserProfile?> signInWithGoogle() async {
    _isDemoMode = false;
    try {
      if (kIsWeb) {
        // Volta para /login; o Supabase troca o código pela sessão ao abrir
        await _client.auth.signInWithOAuth(
          OAuthProvider.google,
          redirectTo: '${Uri.base.origin}/login',
        );
        return null;
      }

      final google = GoogleSignIn.instance;
      if (!_googleInitialized) {
        await google.initialize(
          serverClientId: GoogleAuthConfig.webClientId,
          clientId: defaultTargetPlatform == TargetPlatform.iOS
              ? GoogleAuthConfig.iosClientId
              : null,
        );
        _googleInitialized = true;
      }

      final GoogleSignInAccount account;
      try {
        account = await google.authenticate();
      } on GoogleSignInException catch (e) {
        if (e.code == GoogleSignInExceptionCode.canceled ||
            e.code == GoogleSignInExceptionCode.interrupted) {
          return null;
        }
        throw AuthFailure('Não foi possível entrar com o Google (${e.code.name}).');
      }

      final idToken = account.authentication.idToken;
      if (idToken == null) {
        throw const AuthFailure('O Google não devolveu a identificação da conta.');
      }
      final authorization = await account.authorizationClient
          .authorizationForScopes(const ['email', 'profile']);

      final res = await _client.auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: idToken,
        accessToken: authorization?.accessToken,
      );
      final user = res.user;
      if (user == null) {
        throw const AuthFailure('Falha ao entrar com o Google.');
      }
      await _loadProfileAndHouse(user);
      return _currentUser ??
          UserProfile(
            id: user.id,
            email: user.email ?? '',
            fullName: user.userMetadata?['full_name'] as String? ??
                user.email ??
                'Usuário',
          );
    } on AuthException catch (e) {
      throw AuthFailure(authErrorMessage(e));
    } catch (e) {
      if (e is Failure) rethrow;
      throw AuthFailure('Erro ao entrar com o Google: $e');
    }
  }

  @override
  Future<void> signInDemo({required String memberId}) async {
    _isDemoMode = true;
    // Modo demo com sessão local provisória caso sem rede Supabase
    _currentUser = UserProfile(
      id: memberId,
      email: memberId == 'member_carlos'
          ? 'carlos@omnilar.com'
          : 'marina@omnilar.com',
      fullName: memberId == 'member_carlos' ? 'Carlos Eduardo' : 'Marina Silva',
    );
    _authStateController.add(_currentUser);

    final houses = await getUserHouses();
    _currentHouse = houses.isNotEmpty
        ? houses.first
        : const House(
            id: 'house_nossa_casa',
            name: 'Nossa Casa',
            cycleStartDay: 5,
            timezone: 'America/Sao_Paulo',
            createdBy: 'member_carlos',
          );
    _houseStateController.add(_currentHouse);
  }

  @override
  Future<void> acceptTerms(String version) async {
    if (_isDemoMode) return;
    try {
      await _client.rpc('accept_terms', params: {'p_version': version});
    } catch (e) {
      throw ServerFailure('Não foi possível registrar o aceite: $e');
    }
    final user = _currentUser;
    if (user != null) {
      _currentUser = user.copyWith(termsVersion: version);
      _authStateController.add(_currentUser);
    }
  }

  @override
  Future<void> setAiConsent(bool given) async {
    if (_isDemoMode) return;
    try {
      await _client.rpc('set_ai_consent', params: {'p_given': given});
    } catch (e) {
      throw ServerFailure('Não foi possível salvar o consentimento: $e');
    }
    final user = _currentUser;
    if (user != null) {
      _currentUser = given ? user.copyWith(aiConsentAt: clock.now()) : user.copyWith(clearAiConsent: true);
      _authStateController.add(_currentUser);
    }
  }

  @override
  Future<String> exportMyData() async {
    if (_isDemoMode) {
      throw const AuthFailure('No modo demo não há dados da conta para baixar.');
    }
    try {
      final data = await _client.rpc('export_my_data');
      return const JsonEncoder.withIndent('  ').convert(data);
    } catch (e) {
      throw ServerFailure('Não foi possível gerar o arquivo dos seus dados: $e');
    }
  }

  @override
  Future<AccountDeletionPreview> getAccountDeletionPreview() async {
    if (_isDemoMode) return _demoDeletionPreview(_currentHouse?.name);
    try {
      final result = await _client.rpc('account_deletion_preview');
      return AccountDeletionPreview.fromJson(Map<String, dynamic>.from(result as Map));
    } catch (e) {
      throw ServerFailure('Não foi possível carregar o que muda com a exclusão: $e');
    }
  }

  @override
  Future<void> deleteAccount({required String password}) async {
    if (_isDemoMode) {
      throw const AuthFailure('No modo demo a conta não é excluída.');
    }
    try {
      await _client.functions.invoke(
        'delete-account',
        body: {'password': password, 'confirm': 'EXCLUIR'},
      );
    } on FunctionException catch (e) {
      final details = e.details;
      final message = details is Map ? details['error'] as String? : null;
      throw AuthFailure(message ?? 'Não foi possível excluir a conta agora. Tente de novo.');
    } catch (e) {
      if (e is Failure) rethrow;
      throw const AuthFailure('Não foi possível excluir a conta agora. Tente de novo.');
    }
  }

  @override
  Future<void> signOut() async {
    _isDemoMode = false;
    // A cópia local é desta conta: sai junto
    await OfflineSnapshot.instance.clearAll();
    await _client.auth.signOut();
    // No celular, esquece a conta Google para poder escolher outra
    if (_googleInitialized) {
      try {
        await GoogleSignIn.instance.signOut();
      } catch (_) {}
    }
    _currentUser = null;
    _currentHouse = null;
    _authStateController.add(null);
    _houseStateController.add(null);
  }

  @override
  Future<UserProfile> updateProfile({
    required String fullName,
    String? email,
    String? pixKey,
  }) async {
    final trimmedName = fullName.trim();
    final trimmedEmail = email?.trim();
    final trimmedPixKey = pixKey?.trim();

    if (_isDemoMode) {
      final updatedEmail = (trimmedEmail != null && trimmedEmail.isNotEmpty)
          ? trimmedEmail
          : (_currentUser?.email ?? '');
      _currentUser =
          _currentUser?.copyWith(
            fullName: trimmedName,
            email: updatedEmail,
            pixKey: pixKey != null ? (trimmedPixKey!.isEmpty ? null : trimmedPixKey) : _currentUser?.pixKey,
          ) ??
          UserProfile(
            id: 'member_demo',
            email: updatedEmail,
            fullName: trimmedName,
            pixKey: (trimmedPixKey != null && trimmedPixKey.isNotEmpty) ? trimmedPixKey : null,
          );
      _authStateController.add(_currentUser);
      return _currentUser!;
    }

    final user = _client.auth.currentUser;
    if (user == null) {
      throw const AuthFailure('Usuário não autenticado.');
    }

    try {
      final emailChanged =
          trimmedEmail != null &&
          trimmedEmail.isNotEmpty &&
          trimmedEmail.toLowerCase() != (user.email ?? '').toLowerCase();

      String activeEmail = _currentUser?.email ?? user.email ?? '';

      if (emailChanged) {
        final updateRes = await _client.auth.updateUser(
          UserAttributes(email: trimmedEmail, data: {'full_name': trimmedName}),
        );
        if (updateRes.user?.email != null) {
          activeEmail = updateRes.user!.email!;
        }
      } else {
        await _client.auth.updateUser(
          UserAttributes(data: {'full_name': trimmedName}),
        );
      }

      final updateData = <String, dynamic>{
        'full_name': trimmedName,
        'updated_at': clock.now().toUtc().toIso8601String(),
      };
      if (emailChanged && activeEmail == trimmedEmail) {
        updateData['email'] = trimmedEmail;
      }
      if (pixKey != null) {
        updateData['pix_key'] = trimmedPixKey!.isEmpty ? null : trimmedPixKey;
      }

      try {
        await _client.from('profiles').update(updateData).eq('id', user.id);
      } catch (errProfile) {
        debugPrint('[updateProfile] Aviso ao atualizar profiles: $errProfile');
      }

      _currentUser =
          _currentUser?.copyWith(
            fullName: trimmedName,
            email: activeEmail,
            pixKey: pixKey != null ? (trimmedPixKey!.isEmpty ? null : trimmedPixKey) : _currentUser?.pixKey,
          ) ??
          UserProfile(
            id: user.id,
            email: activeEmail,
            fullName: trimmedName,
            pixKey: (trimmedPixKey != null && trimmedPixKey.isNotEmpty) ? trimmedPixKey : null,
          );

      _authStateController.add(_currentUser);
      return _currentUser!;
    } on AuthException catch (e) {
      throw AuthFailure(authErrorMessage(e));
    } catch (e) {
      if (e is Failure) rethrow;
      throw ServerFailure('Erro ao atualizar perfil: $e');
    }
  }

  @override
  Future<List<House>> getUserHouses() async {
    final houses = await _getMemberHouses();
    return houses.where((h) => !h.isArchived).toList();
  }

  @override
  Future<List<House>> getArchivedHouses() async {
    final houses = await _getMemberHouses();
    return houses.where((h) => h.isArchived).toList();
  }

  @override
  Future<House?> reconcileCurrentHouse() async {
    final userId = _currentUser?.id ?? _client.auth.currentUser?.id;
    if (userId == null || _isDemoMode) return _currentHouse;
    final houses = await getUserHouses();
    final current = _currentHouse;
    final fresh = current == null ? null : houses.where((h) => h.id == current.id).firstOrNull;
    if (fresh != null) return _currentHouse;
    _currentHouse = houses.isEmpty ? null : await _resolveActiveHouse(houses, userId);
    if (_currentHouse != null) await _saveLastSelectedHouse(userId, _currentHouse!.id);
    _houseStateController.add(_currentHouse);
    return _currentHouse;
  }

  String get _seenArchivedKey =>
      'archived_house_notices_seen_${_currentUser?.id ?? _client.auth.currentUser?.id ?? ''}';

  @override
  Future<Set<String>> getSeenArchivedNotices() async {
    try {
      final raw = await _storage.read(key: _seenArchivedKey);
      if (raw == null || raw.isEmpty) return {};
      return raw.split(',').where((k) => k.isNotEmpty).toSet();
    } catch (_) {
      return {};
    }
  }

  @override
  Future<void> markArchivedNoticeSeen(String noticeKey) async {
    try {
      final seen = await getSeenArchivedNotices();
      seen.add(noticeKey);
      await _storage.write(key: _seenArchivedKey, value: seen.join(','));
    } catch (_) {}
  }

  /// Todas as casas de que o usuário é morador, arquivadas ou não.
  Future<List<House>> _getMemberHouses() async {
    final userId = _currentUser?.id ?? _client.auth.currentUser?.id;
    if (userId == null) return [];

    try {
      final rows = await OfflineSnapshot.instance.rows(
        'houses',
        () async => await _client
            .from('house_members')
            .select('house:houses(*)')
            .eq('user_id', userId)
            // Casa de onde o usuário já saiu não é mais dele
            .isFilter('left_at', null)
            .order('joined_at'),
      );

      final houses = <House>[];
      for (final r in rows) {
        final h = r['house'] as Map<String, dynamic>?;
        if (h != null) {
          final archivedAtRaw = h['archived_at'] as String?;
          houses.add(
            House(
              id: h['id'] as String,
              name: h['name'] as String,
              cycleStartDay: (h['cycle_start_day'] as num?)?.toInt() ?? 5,
              cycleDayChanges: CycleDayChange.listFromJson(h['cycle_day_schedule']),
              transitionMinDays: CycleSchedule.transitionDaysFromParams(h['folego_params']),
              timezone: h['timezone'] as String? ?? 'America/Sao_Paulo',
              createdBy: h['created_by'] as String? ?? userId,
              pixKey: h['pix_key'] as String?,
              pixKeyType: h['pix_key_type'] as String?,
              pixKeyHolderName: h['pix_key_holder_name'] as String?,
              pixKeyBank: h['pix_key_bank'] as String?,
              archivedAt: archivedAtRaw != null ? DateTime.tryParse(archivedAtRaw)?.toLocal() : null,
            ),
          );
        }
      }
      return houses;
    } catch (_) {
      return [];
    }
  }

  @override
  Future<House> updateHouse({
    required String houseId,
    String? name,
    int? cycleStartDay,
    String? pixKey,
    String? pixKeyType,
    String? pixKeyHolderName,
    String? pixKeyBank,
  }) async {
    try {
      // O dia de início do ciclo não é gravado direto: a troca vale a partir do
      // fim do ciclo em andamento, e o banco guarda desde quando.
      final current = _currentHouse?.id == houseId ? _currentHouse : null;
      if (cycleStartDay != null && cycleStartDay != current?.cycleStartDay) {
        final schedule = current?.cycleSchedule ?? CycleSchedule(cycleStartDay);
        final change = schedule.planChange(clock.now(), cycleStartDay);
        await _client.rpc('change_house_cycle_start_day', params: {
          'p_house_id': houseId,
          'p_new_day': cycleStartDay,
          'p_from': change.from.toIso8601String().split('T')[0],
        });
      }

      final updates = <String, dynamic>{
        if (name != null) 'name': name.trim(),
        if (pixKey != null) 'pix_key': pixKey.trim().isEmpty ? null : pixKey.trim(),
        if (pixKeyType != null) 'pix_key_type': pixKeyType,
        if (pixKeyHolderName != null) 'pix_key_holder_name': pixKeyHolderName.trim().isEmpty ? null : pixKeyHolderName.trim(),
        if (pixKeyBank != null) 'pix_key_bank': pixKeyBank.trim().isEmpty ? null : pixKeyBank.trim(),
        'updated_at': clock.now().toUtc().toIso8601String(),
      };

      final updatedRow = await _client
          .from('houses')
          .update(updates)
          .eq('id', houseId)
          .select()
          .single();

      final updatedHouse = House(
        id: updatedRow['id'] as String,
        name: updatedRow['name'] as String,
        cycleStartDay: (updatedRow['cycle_start_day'] as num?)?.toInt() ?? 5,
        cycleDayChanges: CycleDayChange.listFromJson(updatedRow['cycle_day_schedule']),
        transitionMinDays: CycleSchedule.transitionDaysFromParams(updatedRow['folego_params']),
        timezone: updatedRow['timezone'] as String? ?? 'America/Sao_Paulo',
        createdBy: updatedRow['created_by'] as String?,
        pixKey: updatedRow['pix_key'] as String?,
        pixKeyType: updatedRow['pix_key_type'] as String?,
        pixKeyHolderName: updatedRow['pix_key_holder_name'] as String?,
        pixKeyBank: updatedRow['pix_key_bank'] as String?,
      );

      if (_currentHouse?.id == houseId) {
        _currentHouse = updatedHouse;
        _houseStateController.add(_currentHouse);
      }

      return updatedHouse;
    } catch (e) {
      throw ServerFailure('Erro ao atualizar dados da casa: $e');
    }
  }

  @override
  Future<House> createHouse({
    required String name,
    int cycleStartDay = 5,
    int initialReserveCents = 0,
    int initialCashCents = 0,
  }) async {
    final userId = _currentUser?.id ?? _client.auth.currentUser?.id;
    if (userId == null) {
      throw const AuthFailure(
        'Usuário precisa estar autenticado para criar uma casa.',
      );
    }

    try {
      // 1. Tenta criar através da RPC atômica segura (evita conflito de RLS entre houses e house_members)
      try {
        final rpcResult = await _client.rpc(
          'create_house_with_owner',
          params: {'p_name': name.trim(), 'p_cycle_start_day': cycleStartDay},
        );

        if (rpcResult != null) {
          final houseMap = rpcResult as Map<String, dynamic>;
          final house = House(
            id: houseMap['id'] as String,
            name: houseMap['name'] as String,
            cycleStartDay:
                (houseMap['cycle_start_day'] as num?)?.toInt() ?? cycleStartDay,
            cycleDayChanges: CycleDayChange.listFromJson(houseMap['cycle_day_schedule']),
            transitionMinDays: CycleSchedule.transitionDaysFromParams(houseMap['folego_params']),
            timezone: houseMap['timezone'] as String? ?? 'America/Sao_Paulo',
            createdBy: userId,
            pixKey: houseMap['pix_key'] as String?,
            pixKeyType: houseMap['pix_key_type'] as String?,
            pixKeyHolderName: houseMap['pix_key_holder_name'] as String?,
            pixKeyBank: houseMap['pix_key_bank'] as String?,
          );

          // O saldo inicial é gravado antes de a casa aparecer no app
          await _saveInitialBalance(house, initialReserveCents, initialCashCents);
          _currentHouse = house;
          await _saveLastSelectedHouse(userId, house.id);
          _houseStateController.add(_currentHouse);
          return house;
        }
      } catch (rpcErr) {
        debugPrint(
          '[createHouse] RPC create_house_with_owner não disponível ou falhou: $rpcErr',
        );
        // Segue para fallback direto caso a RPC ainda não tenha sido executada no SQL Editor
      }

      // 2. Inserção direta nas tabelas
      final houseRow = await _client
          .from('houses')
          .insert({
            'name': name.trim(),
            'cycle_start_day': cycleStartDay,
            'created_by': userId,
          })
          .select()
          .single();

      final houseId = houseRow['id'] as String;

      // Adiciona o criador como membro owner de forma resiliente
      try {
        await _client.from('house_members').insert({
          'house_id': houseId,
          'user_id': userId,
          'role': 'owner',
          'default_split_percent': 100.0,
        });
      } catch (errMember) {
        // Se a coluna default_split_percent não existir no schema cache, insere sem ela
        if (errMember.toString().contains('default_split_percent') ||
            (errMember is PostgrestException && errMember.code == 'PGRST204')) {
          await _client.from('house_members').insert({
            'house_id': houseId,
            'user_id': userId,
            'role': 'owner',
          });
        } else {
          rethrow;
        }
      }

      // 3. Inicializa lista de compras padrão
      try {
        await _client.from('shopping_lists').insert({
          'house_id': houseId,
          'name': 'Supermercado & Feira',
          'icon': 'shopping_cart_outlined',
          'is_default': true,
          'created_by': userId,
        });
      } catch (errList) {
        debugPrint(
          '[createHouse] Falha não impeditiva ao criar lista de compras padrão: $errList',
        );
      }

      // 4. Inicializa formas de pagamento padrão (Caixa da Casa, Pix, Dinheiro)
      try {
        await _client.from('payment_methods').insert([
          {
            'house_id': houseId,
            'name': 'Caixa da Casa',
            'type': 'account',
            'is_active': true,
            'created_by': userId,
          },
          {
            'house_id': houseId,
            'name': 'Pix',
            'type': 'pix',
            'is_active': true,
            'created_by': userId,
          },
          {
            'house_id': houseId,
            'name': 'Dinheiro em Espécie',
            'type': 'cash',
            'is_active': true,
            'created_by': userId,
          },
        ]);
      } catch (errPm) {
        debugPrint(
          '[createHouse] Falha não impeditiva ao criar formas de pagamento padrão: $errPm',
        );
      }

      // 5. Inicializa categorias essenciais
      try {
        await _client.from('categories').insert([
          {
            'house_id': houseId,
            'name': 'Supermercado',
            'icon': 'shopping_cart_outlined',
            'color_hex': '#10B981',
            'is_active': true,
            'created_by': userId,
          },
          {
            'house_id': houseId,
            'name': 'Moradia & Aluguel',
            'icon': 'home_outlined',
            'color_hex': '#3B82F6',
            'is_active': true,
            'created_by': userId,
          },
          {
            'house_id': houseId,
            'name': 'Contas (Luz, Água, Internet)',
            'icon': 'bolt_outlined',
            'color_hex': '#F59E0B',
            'is_active': true,
            'created_by': userId,
          },
          {
            'house_id': houseId,
            'name': 'Transporte & Carro',
            'icon': 'directions_car_outlined',
            'color_hex': '#EC4899',
            'is_active': true,
            'created_by': userId,
          },
          {
            'house_id': houseId,
            'name': 'Lazer & Restaurantes',
            'icon': 'restaurant_outlined',
            'color_hex': '#8B5CF6',
            'is_active': true,
            'created_by': userId,
          },
          {
            'house_id': houseId,
            'name': 'Saúde & Farmácia',
            'icon': 'local_hospital_outlined',
            'color_hex': '#EF4444',
            'is_active': true,
            'created_by': userId,
          },
        ]);
      } catch (errCat) {
        debugPrint(
          '[createHouse] Falha não impeditiva ao criar categorias padrão: $errCat',
        );
      }

      // 6. Inicializa a caixinha padrão (sem meta, saldo zero)
      try {
        await _client.from('savings_vaults').insert({
          'house_id': houseId,
          'name': 'Reserva da Casa',
          'icon': 'savings',
          'color_hex': '#10B981',
        });
      } catch (errVault) {
        debugPrint(
          '[createHouse] Falha não impeditiva ao criar caixinha padrão: $errVault',
        );
      }

      final house = House(
        id: houseId,
        name: houseRow['name'] as String,
        cycleStartDay:
            (houseRow['cycle_start_day'] as num?)?.toInt() ?? cycleStartDay,
        cycleDayChanges: CycleDayChange.listFromJson(houseRow['cycle_day_schedule']),
        transitionMinDays: CycleSchedule.transitionDaysFromParams(houseRow['folego_params']),
        timezone: houseRow['timezone'] as String? ?? 'America/Sao_Paulo',
        createdBy: userId,
        pixKey: houseRow['pix_key'] as String?,
        pixKeyType: houseRow['pix_key_type'] as String?,
        pixKeyHolderName: houseRow['pix_key_holder_name'] as String?,
        pixKeyBank: houseRow['pix_key_bank'] as String?,
      );

      await _saveInitialBalance(house, initialReserveCents, initialCashCents);
      _currentHouse = house;
      await _saveLastSelectedHouse(userId, house.id);
      _houseStateController.add(_currentHouse);
      return house;
    } catch (e) {
      throw ServerFailure('Erro ao criar casa: $e');
    }
  }

  Future<void> _saveLastSelectedHouse(String userId, String houseId) async {
    try {
      await _storage.write(key: 'last_selected_house_id_$userId', value: houseId);
    } catch (_) {}
  }

  /// Dinheiro que a casa já tinha ao nascer (0093): a reserva entra na Reserva
  /// da Casa e o saldo da conta vira a sobra do ciclo em andamento. Falha não
  /// impede a criação: dá para informar depois em Ajustes.
  Future<void> _saveInitialBalance(House house, int reserveCents, int cashCents) async {
    if (reserveCents <= 0 && cashCents <= 0) return;
    try {
      final cycleStart = house.cycleSchedule.cycleFor(clock.now()).startDate;
      await _client.rpc('set_house_initial_balance', params: {
        'p_house_id': house.id,
        'p_reserve_cents': reserveCents > 0 ? reserveCents : 0,
        'p_cash_cents': cashCents > 0 ? cashCents : 0,
        'p_cycle_start': cycleStart.toIso8601String().split('T')[0],
      });
    } catch (err) {
      debugPrint('[createHouse] Falha não impeditiva ao gravar o saldo inicial: $err');
    }
  }

  @override
  Future<House> joinHouseWithInvite(String inviteCode) async {
    final userId = _currentUser?.id ?? _client.auth.currentUser?.id;
    if (userId == null) {
      throw const AuthFailure('Usuário precisa estar autenticado.');
    }

    try {
      // A RPC valida o convite (validade e uso único) e registra a entrada na casa.
      final Map<String, dynamic> houseRow;
      try {
        houseRow = Map<String, dynamic>.from(
          await _client.rpc(
            'join_house_with_invite',
            params: {'p_code': inviteCode.trim().toUpperCase()},
          ) as Map,
        );
      } on PostgrestException catch (e) {
        if (e.message.contains('convite')) {
          throw const AuthFailure('Código de convite inválido ou expirado.');
        }
        rethrow;
      }

      final house = House(
        id: houseRow['id'] as String,
        name: houseRow['name'] as String,
        cycleStartDay: (houseRow['cycle_start_day'] as num?)?.toInt() ?? 5,
        cycleDayChanges: CycleDayChange.listFromJson(houseRow['cycle_day_schedule']),
        transitionMinDays: CycleSchedule.transitionDaysFromParams(houseRow['folego_params']),
        timezone: houseRow['timezone'] as String? ?? 'America/Sao_Paulo',
        createdBy: houseRow['created_by'] as String? ?? '',
        pixKey: houseRow['pix_key'] as String?,
        pixKeyType: houseRow['pix_key_type'] as String?,
        pixKeyHolderName: houseRow['pix_key_holder_name'] as String?,
        pixKeyBank: houseRow['pix_key_bank'] as String?,
      );

      _currentHouse = house;
      await _saveLastSelectedHouse(userId, house.id);
      _houseStateController.add(_currentHouse);
      return house;
    } catch (e) {
      if (e is AuthFailure) rethrow;
      throw ServerFailure('Erro ao entrar na casa: $e');
    }
  }

  @override
  Future<void> selectHouse(String houseId) async {
    final houses = await getUserHouses();
    final match = houses.where((h) => h.id == houseId).firstOrNull;
    if (match != null) {
      _currentHouse = match;
      final userId = _currentUser?.id ?? _client.auth.currentUser?.id;
      if (userId != null) {
        await _saveLastSelectedHouse(userId, match.id);
      }
      _houseStateController.add(_currentHouse);
    }
  }

  @override
  Future<List<HouseMemberInfo>> getHouseMembers(String houseId) async {
    try {
      final rows = await _client
          .from('house_members')
          .select('id, house_id, user_id, role, joined_at, profile:profiles(*)')
          .eq('house_id', houseId);

      return rows.map((r) {
        final prof = r['profile'] as Map<String, dynamic>?;
        return HouseMemberInfo(
          id: r['id'] as String,
          houseId: r['house_id'] as String,
          userId: r['user_id'] as String,
          role: r['role'] as String? ?? 'member',
          joinedAt:
              DateTime.tryParse(r['joined_at'] as String? ?? '')?.toLocal() ??
              clock.now(),
          profile: UserProfile(
            id: r['user_id'] as String,
            email: prof?['email'] as String? ?? '',
            fullName: prof?['full_name'] as String? ?? 'Membro',
            avatarUrl: prof?['avatar_url'] as String?,
            phone: prof?['phone'] as String?,
            pixKey: prof?['pix_key'] as String?,
          ),
        );
      }).toList();
    } catch (_) {
      try {
        final rows = await _client
            .from('house_members')
            .select('id, house_id, user_id, role, joined_at')
            .eq('house_id', houseId);

        final userIds = rows.map((r) => r['user_id'] as String).toList();
        final profiles = userIds.isNotEmpty
            ? await _client
                  .from('profiles')
                  .select()
                  .filter('id', 'in', userIds)
            : <Map<String, dynamic>>[];
        final profileMap = {for (final p in profiles) p['id'] as String: p};

        return rows.map((r) {
          final uId = r['user_id'] as String;
          final prof = profileMap[uId];
          return HouseMemberInfo(
            id: r['id'] as String,
            houseId: r['house_id'] as String,
            userId: uId,
            role: r['role'] as String? ?? 'member',
            joinedAt:
                DateTime.tryParse(r['joined_at'] as String? ?? '')?.toLocal() ??
                clock.now(),
            profile: UserProfile(
              id: uId,
              email: prof?['email'] as String? ?? '',
              fullName: prof?['full_name'] as String? ?? 'Membro',
              avatarUrl: prof?['avatar_url'] as String?,
              phone: prof?['phone'] as String?,
              pixKey: prof?['pix_key'] as String?,
            ),
          );
        }).toList();
      } catch (_) {
        return [];
      }
    }
  }

  @override
  Future<String> createHouseInvite(String houseId) async {
    try {
      final currentUserId = _currentUser?.id ?? _client.auth.currentUser?.id;
      final code = _generateInviteCode();
      await _client.from('house_invites').insert({
        'house_id': houseId,
        'code': code,
        'created_by': ?currentUserId,
        'expires_at': clock.now()
            .toUtc()
            .add(const Duration(days: 7))
            .toIso8601String(),
      });
      return code;
    } catch (e) {
      throw ServerFailure('Erro ao gerar convite: $e');
    }
  }

  @override
  Future<void> archiveHouse(String houseId) async {
    try {
      await _client.rpc('archive_house', params: {'p_house_id': houseId});
    } on PostgrestException catch (e) {
      throw AuthFailure(e.message);
    } catch (e) {
      throw AuthFailure('Não foi possível arquivar a casa: $e');
    }
  }

  @override
  Future<void> unarchiveHouse(String houseId) async {
    try {
      await _client.rpc('unarchive_house', params: {'p_house_id': houseId});
    } on PostgrestException catch (e) {
      throw AuthFailure(e.message);
    } catch (e) {
      throw AuthFailure('Não foi possível desarquivar a casa: $e');
    }
  }

  @override
  Future<void> deleteHouse(String houseId) async {
    try {
      await _client.rpc('delete_house', params: {'p_house_id': houseId});
    } on PostgrestException catch (e) {
      throw AuthFailure(e.message);
    } catch (e) {
      throw AuthFailure('Não foi possível excluir a casa: $e');
    }
  }

  @override
  Future<void> leaveHouse(String houseId) async {
    try {
      await _client.rpc('leave_house', params: {'p_house_id': houseId});
    } on PostgrestException catch (e) {
      throw AuthFailure(e.message);
    } catch (e) {
      throw AuthFailure('Não foi possível sair da casa: $e');
    }
  }

  /// Código de convite imprevisível (sem caracteres ambíguos como 0/O e 1/I).
  String _generateInviteCode() {
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final random = Random.secure();
    final chars = List.generate(8, (_) => alphabet[random.nextInt(alphabet.length)]);
    return 'LAR${chars.join()}';
  }
}

/// Prévia de exemplo do modo demo (a conta demo não é excluída).
AccountDeletionPreview _demoDeletionPreview(String? houseName) => AccountDeletionPreview(houses: [
      HouseDeletionImpact(
        houseName: houseName ?? 'Casa Demo',
        action: HouseDeletionAction.transfer,
        newOwnerName: 'Marina',
      ),
    ]);
