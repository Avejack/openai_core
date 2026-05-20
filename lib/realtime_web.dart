import 'dart:convert';

import 'openai_client.dart';
import 'realtime.dart';
import 'realtime_session_controller.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

extension RealtimeWebSocket on OpenAIClient {
  Future<WebsocketRealtimeSessionController> createRealtimeWebsocket(
      {required String token,
      RealtimeModel model = RealtimeModel.gptRealtime2,
      String? callId,
      String? orgId,
      String? projectId,
      String? safetyIdentifier,
      List<RealtimeFunctionToolHandler>? initialTools}) async {
    validateRealtimeConversationModel(model);
    if (safetyIdentifier != null) {
      throw UnsupportedError(
        'Browser WebSockets cannot send OpenAI-Safety-Identifier. Bind it when creating the client secret on the server.',
      );
    }

    final url = baseUrl.resolve("realtime").replace(
        scheme: baseUrl.scheme.replaceFirst("http", "ws"),
        queryParameters: {if (callId != null) "call_id": callId, "model": model.toJson()});

    final ws = await WebSocketChannel.connect(url, protocols: [
      "realtime",
      // Auth
      "openai-insecure-api-key." + token,
      if (orgId != null) "openai-organization." + orgId,
      if (projectId != null) "openai-project." + projectId,
    ]);

    return WebsocketRealtimeSessionController(webSocket: ws, initialTools: initialTools);
  }

  Future<WebsocketRealtimeSessionController> createRealtimeTranslationWebsocket({
    required String token,
    RealtimeModel model = RealtimeModel.gptRealtimeTranslate,
    String? orgId,
    String? projectId,
    String? safetyIdentifier,
  }) async {
    validateRealtimeTranslationModel(model);
    if (safetyIdentifier != null) {
      throw UnsupportedError(
        'Browser WebSockets cannot send OpenAI-Safety-Identifier. Bind it when creating the translation client secret on the server.',
      );
    }

    final url = baseUrl.resolve("realtime/translations").replace(
      scheme: baseUrl.scheme.replaceFirst("http", "ws"),
      queryParameters: {"model": model.toJson()},
    );

    final ws = await WebSocketChannel.connect(url, protocols: [
      "realtime",
      "openai-insecure-api-key." + token,
      if (orgId != null) "openai-organization." + orgId,
      if (projectId != null) "openai-project." + projectId,
    ]);

    return WebsocketRealtimeSessionController(webSocket: ws);
  }
}

class WebsocketRealtimeSessionController extends RealtimeSessionController {
  WebsocketRealtimeSessionController({required this.webSocket, super.initialTools}) {
    _eventLoop();
  }

  @override
  void dispose() {
    super.dispose();
    webSocket.sink.close();
  }

  void _eventLoop() async {
    await for (final event in webSocket.stream) {
      if (serverEventsController.isClosed) {
        break;
      }

      try {
        serverEventsController.add(RealtimeEvent.fromJson(jsonDecode(event)));
      } catch (err, stackTrace) {
        serverEventsController.addError(err, stackTrace);
      }
    }
  }

  final WebSocketChannel webSocket;

  @override
  void send(RealtimeEvent event) {
    webSocket.sink.add(jsonEncode(event.toJson()));
    super.send(event);
  }
}
