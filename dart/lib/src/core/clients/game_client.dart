import 'dart:async';

import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:riverpod/legacy.dart';

import '../../../game_scaffold_dart.dart';

part 'game_client.freezed.dart';

final gameInfoProvider = Provider<GameClientInfo>(
  (ref) => ref.watch(multiplayerGameClientProvider(ref.watch(playerIDProvider))),
  dependencies: [multiplayerGameClientProvider, playerIDProvider],
);

final gameClientProvider = Provider<MultiplayerGameClient>(
  (ref) => ref.watch(multiplayerGameClientProvider(ref.watch(playerIDProvider)).notifier),
  dependencies: [multiplayerGameClientProvider, playerIDProvider],
);

final multiplayerGameClientProvider = StateNotifierProvider.family<MultiplayerGameClient, GameClientInfo, PlayerID>(
  MultiplayerGameClient.new,
  dependencies: [singleConfig, gameService],
  name: 'MultiplayerGameClient',
);

class MultiplayerGameClient extends StateNotifier<GameClientInfo> {
  MultiplayerGameClient(this.ref, this.multiplayerID) : super(const GameClientInfo(null)) {
    final service = ref.watch(gameService);

    connect(service);
  }
  final PlayerID multiplayerID;
  final Ref ref;

  void exitGame() {
    state = state.copyWith(config: null, code: null);
    fetchOldGames();
  }

  void connect(GameService service) {
    unawaited(
      service.connect().map((conn) {
        if (conn) {
          state = GameClientInfo(
            service,
            playerName: state.playerName,
            config: state.config,
            games: state.games,
            code: state.code,
          );
          fetchOldGames();
          ref.listen(singleConfig, (_, value) {
            setGameConfig(value);
          });
          ref.onDispose(service.disconnect);
        } else {
          if (mounted) {
            state = state.copyWith(service: null);
          }
        }
      }).toList(),
    );
  }

  T service<T>(T Function(GameService) service) =>
      state.connected ? service(state.service!) : throw Exception('Not connected');

  void setGameCode(GameCode code) => state = state.copyWith(code: code);
  void setPlayerName(PlayerName playerName) => state = state.copyWith(playerName: playerName);
  void setGameConfig(GameConfig config) => state = state.copyWith(config: config);
  void fetchOldGames() {
    unawaited(
      service((c) async {
        // Read [state] only once the games are here: it may have changed while
        // waiting, such as by joining a game right after leaving one.
        final games = await c.getGames(multiplayerID);
        if (mounted) {
          state = state.copyWith(games: games);
        }
      }),
    );
  }

  Future<GameCode> createGame() async {
    final code = await service((c) => c.createGame(multiplayerID, state.config!));
    setGameCode(code);
    return code;
  }

  /// Joins the game in [state.code], recording [GameClientInfo.joinError] when
  /// the server refuses so the UI can explain why.
  Future<MaybeError<PlayerName>> joinGame() => service((c) async {
    final result = await c.joinGame(multiplayerID, state.code!, state.playerName ?? '');
    if (mounted) {
      state = state.copyWith(joinError: result.hasError ? result.error : null);
    }
    return result;
  });

  Future<bool> deleteGame(GameCode code) => service((c) async {
    final result = await c.deleteGame(multiplayerID, code);
    state = state.copyWith(code: null, games: null);
    fetchOldGames();
    return result;
  });
}

@freezed
sealed class GameClientInfo with _$GameClientInfo {
  const factory GameClientInfo(
    @protected GameService? service, {
    String? code,
    PlayerName? playerName,
    GameConfig? config,
    IList<GameInfo>? games,

    /// Why the last join attempt was refused, in words meant for a player.
    /// Null when the last attempt succeeded or none has been made.
    String? joinError,
  }) = _GameClientInfo;
  const GameClientInfo._();
  bool get connected => service != null;
  bool get canCreateGame => connected && config != null;
  bool get canJoinGame => connected && code != null;
}
