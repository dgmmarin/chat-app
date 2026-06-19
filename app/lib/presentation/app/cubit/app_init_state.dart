import 'package:equatable/equatable.dart';

sealed class AppInitState extends Equatable {
  const AppInitState();
}

final class AppInitLoading extends AppInitState {
  const AppInitLoading();
  @override List<Object?> get props => [];
}

final class AppInitAuthenticated extends AppInitState {
  const AppInitAuthenticated();
  @override List<Object?> get props => [];
}

final class AppInitUnauthenticated extends AppInitState {
  const AppInitUnauthenticated();
  @override List<Object?> get props => [];
}
