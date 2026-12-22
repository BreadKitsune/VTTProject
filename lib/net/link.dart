import 'dart:async';
import 'dart:io';

/// Canal de mensagens (texto JSON) entre o mestre e um jogador. Pode ser um
/// WebSocket (rede local, IPv6, porta aberta) ou o túnel UDP direto (P2P).
abstract class Link {
  /// Mensagens recebidas (String).
  Stream<dynamic> get stream;
  void add(String message);
  Future<void> close();
  bool get isClosed;

  /// De onde o outro lado fala (para mensagens de erro e logs).
  String get remote;

  /// Bytes ainda esperando para sair (para não empilhar arquivos demais).
  int get backlog;
}

class WebSocketLink implements Link {
  WebSocketLink(this.socket, this.remote);
  final WebSocket socket;
  @override
  final String remote;

  @override
  Stream<dynamic> get stream => socket;
  @override
  void add(String message) => socket.add(message);
  @override
  Future<void> close() => socket.close();
  @override
  bool get isClosed => socket.closeCode != null;
  @override
  int get backlog => 0;
}
