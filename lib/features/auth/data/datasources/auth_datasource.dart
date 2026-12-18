import '../../domain/entities/user_profile.dart';
import '../../domain/entities/account_deletion_preview.dart';
import '../../domain/entities/house.dart';
import '../../domain/entities/house_member_info.dart';

abstract class AuthDataSource {
  Stream<UserProfile?> get authStateChanges;
  Stream<House?> get houseChanges;

  UserProfile? get currentUser;
  House? get currentHouse;
  bool get isDemoMode;

  /// Há uma sessão salva cujo perfil e casa ainda estão sendo carregados.
  bool get isRestoringSession => false;

  Future<UserProfile> signInWithEmailPassword(String email, String password);
  /// Devolve `null` quando a conta foi criada mas espera a confirmação do
  /// e-mail (código enviado para a caixa postal).
  Future<UserProfile?> signUpWithEmailPassword({
    required String email,
    required String password,
    required String fullName,
  });

  /// Confirma o e-mail do cadastro com o código recebido e abre a sessão.
  Future<UserProfile> verifySignUpCode({
    required String email,
    required String code,
  });

  /// Reenvia o código de confirmação do cadastro.
  Future<void> resendSignUpCode(String email);

  /// Envia o código de redefinição de senha. Não revela se o e-mail tem conta.
  Future<void> requestPasswordReset(String email);

  /// Confere o código de redefinição, grava a nova senha e abre a sessão.
  Future<UserProfile> resetPasswordWithCode({
    required String email,
    required String code,
    required String newPassword,
  });

  /// Novo e-mail pedido que ainda espera confirmação, se houver.
  String? get pendingEmailChange => null;

  /// Formas de entrar ligadas à conta ('email', 'google').
  List<String> get signInProviders => const ['email'];

  /// Troca a senha de quem está logado, conferindo a senha atual.
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  });

  /// Pede a troca do e-mail de acesso; o Supabase envia o(s) código(s).
  Future<void> requestEmailChange(String newEmail);

  /// Confere um código da troca de e-mail. Devolve `true` quando a troca
  /// terminou e `false` quando ainda falta o código do outro endereço.
  Future<bool> confirmEmailChange({required String email, required String code});
  /// Entra com a conta Google. Na web a página vai para o Google e volta
  /// logada, então devolve `null`; no celular devolve o usuário, ou `null`
  /// se a pessoa desistiu.
  Future<UserProfile?> signInWithGoogle();
  Future<void> signInDemo({required String memberId});
  /// O que a exclusão da conta faria com as casas e os empréstimos.
  Future<AccountDeletionPreview> getAccountDeletionPreview();

  /// Exclui a conta de quem está logado (confere a senha de novo).
  Future<void> deleteAccount({required String password});

  /// Registra o aceite da versão [version] dos Termos e da Política.
  Future<void> acceptTerms(String version);

  /// Permite ([given]) ou retira o consentimento para a leitura por IA.
  Future<void> setAiConsent(bool given);

  /// Os dados da própria conta, em JSON (LGPD: acesso e portabilidade).
  Future<String> exportMyData();

  Future<void> signOut();
  Future<UserProfile> updateProfile({
    required String fullName,
    String? email,
    String? pixKey,
  });

  Future<List<House>> getUserHouses();
  /// Cria a casa. [initialReserveCents] e [initialCashCents] são o dinheiro
  /// que ela já tinha (0093): reserva guardada e saldo na conta da casa.
  Future<House> createHouse({
    required String name,
    int cycleStartDay = 5,
    int initialReserveCents = 0,
    int initialCashCents = 0,
  });
  Future<House> updateHouse({
    required String houseId,
    String? name,
    int? cycleStartDay,
    String? pixKey,
    String? pixKeyType,
    String? pixKeyHolderName,
    String? pixKeyBank,
  });
  Future<House> joinHouseWithInvite(String inviteCode);
  Future<void> selectHouse(String houseId);
  Future<List<HouseMemberInfo>> getHouseMembers(String houseId);
  Future<String> createHouseInvite(String houseId);

  /// Arquiva a casa (soft-delete, mantém dados e histórico).
  Future<void> archiveHouse(String houseId);

  /// Desarquiva uma casa anteriormente arquivada.
  Future<void> unarchiveHouse(String houseId);

  /// Exclui permanentemente a casa e seus dados associados em cascata.
  Future<void> deleteHouse(String houseId);

  /// Sai da casa (membro deixa a residência).
  Future<void> leaveHouse(String houseId);

  /// Casas arquivadas de que o usuário ainda é morador (não aparecem na lista
  /// de casas, mas o app avisa e mostra o que aconteceu).
  Future<List<House>> getArchivedHouses();

  /// Recarrega as casas ativas e, se a casa aberta saiu da lista (arquivada
  /// por quem criou, por exemplo), passa para outra casa ativa ou para nenhuma.
  /// Devolve a casa aberta depois disso.
  Future<House?> reconcileCurrentHouse();

  /// Avisos de casa arquivada que o usuário já viu neste aparelho.
  Future<Set<String>> getSeenArchivedNotices();

  /// Marca o aviso de casa arquivada como visto neste aparelho.
  Future<void> markArchivedNoticeSeen(String noticeKey);
}
