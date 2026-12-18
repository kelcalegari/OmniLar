import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../notifications/domain/entities/app_notification.dart';
import '../../domain/entities/house.dart';
import '../../domain/repositories/auth_repository.dart';
import 'auth_cubit.dart';
import 'auth_state.dart';

/// Avisos do banco que mudam a lista de casas (migration 0130).
const houseArchiveNotificationTypes = {'house_archived', 'house_unarchived'};

class ArchivedHousesState extends Equatable {
  /// Casas arquivadas de que o usuário ainda é morador.
  final List<House> houses;

  /// Casa que outra pessoa (quem criou) arquivou e que o usuário ainda não
  /// viu neste aparelho. Enquanto houver, o app mostra a tela de casa arquivada.
  final House? notice;

  const ArchivedHousesState({this.houses = const [], this.notice});

  @override
  List<Object?> get props => [houses, notice];
}

/// Acompanha as casas arquivadas: tira o usuário da casa que foi arquivada,
/// mostra o aviso uma vez e mantém a lista para a tela de configurações.
class ArchivedHousesCubit extends Cubit<ArchivedHousesState> {
  final AuthRepository _repository;
  final AuthCubit _authCubit;
  StreamSubscription<AuthState>? _authSubscription;
  StreamSubscription<List<AppNotification>>? _notificationsSubscription;
  AppLifecycleListener? _lifecycle;

  String? _lastAuthKey;
  Set<String> _knownHouseEvents = {};
  bool _refreshing = false;
  bool _refreshAgain = false;
  bool _reloadPending = false;

  ArchivedHousesCubit(
    this._repository,
    this._authCubit, {
    Stream<List<AppNotification>>? notifications,
    bool listenAppLifecycle = true,
  }) : super(const ArchivedHousesState()) {
    _authSubscription = _authCubit.stream.listen(_onAuth);
    _notificationsSubscription = notifications?.listen(_onNotifications);
    if (listenAppLifecycle) {
      // Voltou ao app: a casa pode ter sido arquivada enquanto estava fora
      _lifecycle = AppLifecycleListener(onResume: () => refresh(reloadHouses: true));
    }
    _onAuth(_authCubit.state);
  }

  /// Chave do aviso: a mesma casa arquivada de novo, depois de voltar, avisa outra vez.
  static String noticeKey(House house) =>
      '${house.id}@${house.archivedAt?.toUtc().millisecondsSinceEpoch ?? 0}';

  void _onAuth(AuthState auth) {
    final user = auth.user;
    if (user == null) {
      _lastAuthKey = null;
      _knownHouseEvents = {};
      if (state != const ArchivedHousesState()) emit(const ArchivedHousesState());
      return;
    }
    if (auth.status != AuthStatus.authenticatedWithHouse && auth.status != AuthStatus.authenticatedNoHouse) {
      return;
    }
    final key = '${user.id}|${auth.house?.id}';
    if (key == _lastAuthKey) return;
    _lastAuthKey = key;
    refresh();
  }

  void _onNotifications(List<AppNotification> items) {
    final events = {
      for (final n in items)
        if (houseArchiveNotificationTypes.contains(n.type)) n.id,
    };
    final isNew = events.difference(_knownHouseEvents).isNotEmpty;
    _knownHouseEvents = events;
    if (isNew) refresh(reloadHouses: true);
  }

  /// Confere as casas arquivadas. Com [reloadHouses], recarrega também as
  /// casas ativas (uma casa pode ter sido desarquivada).
  Future<void> refresh({bool reloadHouses = false}) async {
    if (reloadHouses) _reloadPending = true;
    if (_refreshing) {
      _refreshAgain = true;
      return;
    }
    _refreshing = true;
    try {
      do {
        _refreshAgain = false;
        final reload = _reloadPending;
        _reloadPending = false;
        await _refreshOnce(reload);
      } while (_refreshAgain && !isClosed);
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _refreshOnce(bool reloadHouses) async {
    final userId = _authCubit.state.user?.id;
    if (userId == null || isClosed) return;

    List<House> archived;
    try {
      archived = await _repository.getArchivedHouses();
    } catch (_) {
      return;
    }
    if (isClosed || _authCubit.state.user?.id != userId) return;

    // A casa aberta foi arquivada: o app passa para outra casa (ou nenhuma)
    final current = _authCubit.state.house;
    final currentArchived = current != null && archived.any((h) => h.id == current.id);
    if (reloadHouses || currentArchived) {
      await _authCubit.reloadHouses();
      if (isClosed) return;
    }

    final notice = await _nextNotice(archived, userId);
    if (isClosed) return;
    emit(ArchivedHousesState(houses: archived, notice: notice));
  }

  Future<House?> _nextNotice(List<House> archived, String userId) async {
    Set<String> seen;
    try {
      seen = await _repository.getSeenArchivedNotices();
    } catch (_) {
      seen = {};
    }
    // Quem arquivou não precisa ser avisado (só quem criou a casa arquiva)
    return archived.where((h) => h.createdBy != userId && !seen.contains(noticeKey(h))).firstOrNull;
  }

  /// O usuário viu o aviso da casa arquivada: não aparece mais neste aparelho.
  Future<void> acknowledge() async {
    final notice = state.notice;
    final userId = _authCubit.state.user?.id;
    if (notice == null || userId == null) return;
    // Sai da tela na hora; gravar o "visto" não segura a pessoa ali
    final remaining = state.houses;
    emit(ArchivedHousesState(houses: remaining));
    try {
      await _repository.markArchivedNoticeSeen(noticeKey(notice));
    } catch (_) {}
    final next = await _nextNotice(remaining, userId);
    if (!isClosed && next != null) emit(ArchivedHousesState(houses: remaining, notice: next));
  }

  @override
  Future<void> close() {
    _authSubscription?.cancel();
    _notificationsSubscription?.cancel();
    _lifecycle?.dispose();
    return super.close();
  }
}
