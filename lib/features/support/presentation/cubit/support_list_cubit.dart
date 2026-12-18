import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../data/datasources/support_datasource.dart';
import '../../domain/entities/support_models.dart';

enum SupportLoadStatus { initial, loading, success, failure }

class SupportListState extends Equatable {
  final SupportLoadStatus status;
  final List<SupportTicket> tickets;
  final SupportStatus? statusFilter;
  final SupportKind? kindFilter;
  final String? errorMessage;

  const SupportListState({
    this.status = SupportLoadStatus.initial,
    this.tickets = const [],
    this.statusFilter,
    this.kindFilter,
    this.errorMessage,
  });

  int get unreadCount => tickets.where((t) => t.unread).length;

  SupportListState copyWith({
    SupportLoadStatus? status,
    List<SupportTicket>? tickets,
    SupportStatus? statusFilter,
    bool clearStatusFilter = false,
    SupportKind? kindFilter,
    bool clearKindFilter = false,
    String? errorMessage,
  }) => SupportListState(
    status: status ?? this.status,
    tickets: tickets ?? this.tickets,
    statusFilter: clearStatusFilter ? null : (statusFilter ?? this.statusFilter),
    kindFilter: clearKindFilter ? null : (kindFilter ?? this.kindFilter),
    errorMessage: errorMessage,
  );

  @override
  List<Object?> get props => [status, tickets, statusFilter, kindFilter, errorMessage];
}

/// Lista de chamados: os da pessoa ou, com [admin], todos (painel).
class SupportListCubit extends Cubit<SupportListState> {
  final SupportDataSource _ds;
  final bool admin;
  StreamSubscription<void>? _sub;

  SupportListCubit(this._ds, {this.admin = false}) : super(const SupportListState());

  Future<void> load() async {
    _sub ??= (admin ? _ds.watchAllTickets() : _ds.watchMyTickets()).listen((_) => _refresh());
    emit(state.copyWith(status: SupportLoadStatus.loading));
    await _refresh();
  }

  Future<void> _refresh() async {
    try {
      final tickets = admin
          ? await _ds.adminListTickets(status: state.statusFilter, kind: state.kindFilter)
          : await _ds.listMyTickets();
      if (isClosed) return;
      emit(state.copyWith(status: SupportLoadStatus.success, tickets: tickets));
    } catch (e) {
      if (isClosed) return;
      emit(state.copyWith(status: SupportLoadStatus.failure, errorMessage: e.toString()));
    }
  }

  Future<void> setFilters({SupportStatus? status, SupportKind? kind}) async {
    emit(
      state.copyWith(
        statusFilter: status,
        clearStatusFilter: status == null,
        kindFilter: kind,
        clearKindFilter: kind == null,
      ),
    );
    await _refresh();
  }

  @override
  Future<void> close() async {
    await _sub?.cancel();
    return super.close();
  }
}
