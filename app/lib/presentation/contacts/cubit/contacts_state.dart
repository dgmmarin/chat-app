import 'package:equatable/equatable.dart';
import '../../../core/errors.dart';
import '../../../domain/entities/contact.dart';

sealed class ContactsState extends Equatable {
  const ContactsState();
}

final class ContactsInitial extends ContactsState {
  const ContactsInitial();
  @override List<Object?> get props => [];
}

final class ContactsPermissionDenied extends ContactsState {
  const ContactsPermissionDenied();
  @override List<Object?> get props => [];
}

final class ContactsLoading extends ContactsState {
  const ContactsLoading();
  @override List<Object?> get props => [];
}

final class ContactsLoaded extends ContactsState {
  /// Contacts who are registered on the app.
  final List<AppContact> registered;
  /// Contacts not on the app (can be invited).
  final List<AppContact> unregistered;
  /// Result of a manual phone/email search.
  final AppContact? searchResult;

  const ContactsLoaded({
    required this.registered,
    required this.unregistered,
    this.searchResult,
  });
  @override
  List<Object?> get props => [registered, unregistered, searchResult];
}

final class ContactsError extends ContactsState {
  final AppError error;
  const ContactsError(this.error);
  @override List<Object?> get props => [error];
}
