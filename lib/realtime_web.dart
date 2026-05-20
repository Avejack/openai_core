import 'dart:convert';

import 'openai_client.dart';
import 'realtime.dart';
import 'realtime_session_controller.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

extension RealtimeWebSocket on OpenAIClient {
  Future<WebsocketRealtimeSessionController> createRealtimeWebsocket(
      {required String token,
      RealtimeModel model = RealtimeModel.gptRealtime,
      String? callId,
      String? orgId,
      String? projectId,
      String? safetyIdentifier}) async {
    final url = baseUrl.resolve("realtime").replace(
        scheme: baseUrl.scheme.replaceFirst("http", "ws"),
        queryParameters: {if (callId != null) "call_id": callId, "model": model.toJson()});

    final headers = getHeaders({});

    headers!["Authorization"] = "Bearer " + token;

    final ws = await WebSocketChannel.connect(url, protocols: [
      "realtime",
      // Auth
      "openai-insecure-api-key." + token,
      if (orgId != null) "openai-organization." + orgId,
      if (projectId != null) "openai-project." + projectId,
      if (safetyIdentifier != null) "openai-safety-identifier." + safetyIdentifier,
    ]);

    return WebsocketRealtimeSessionController(webSocket: ws, initialTools: []);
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
