import 'dart:convert';
import 'dart:io';

import 'openai_client.dart';
import 'realtime.dart';
import 'realtime_session_controller.dart';

extension RealtimeIO on OpenAIClient {
  Future<WebsocketRealtimeSessionController> createRealtimeWebsocket(
      {required String token,
      RealtimeModel model = RealtimeModel.gptRealtime2,
      String? callId,
      String? orgId,
      String? projectId,
      String? safetyIdentifier,
      List<RealtimeFunctionToolHandler>? initialTools}) async {
    validateRealtimeConversationModel(model);
    final url = baseUrl.resolve("realtime").replace(
        scheme: baseUrl.scheme.replaceFirst("http", "ws"),
        queryParameters: {if (callId != null) "call_id": callId, "model": model.toJson()});

    final headers = getHeaders({});

    headers!["Authorization"] = "Bearer " + token;
    if (orgId != null) {
      headers["OpenAI-Organization"] = orgId;
    }
    if (projectId != null) {
      headers["OpenAI-Project"] = projectId;
    }
    if (safetyIdentifier != null) {
      headers["OpenAI-Safety-Identifier"] = safetyIdentifier;
    }

    final ws = await WebSocket.connect(url.toString(), headers: headers);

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
    final url = baseUrl.resolve("realtime/translations").replace(
      scheme: baseUrl.scheme.replaceFirst("http", "ws"),
      queryParameters: {"model": model.toJson()},
    );

    final headers = getHeaders({})!;
    headers["Authorization"] = "Bearer " + token;
    if (orgId != null) {
      headers["OpenAI-Organization"] = orgId;
    }
    if (projectId != null) {
      headers["OpenAI-Project"] = projectId;
    }
    if (safetyIdentifier != null) {
      headers["OpenAI-Safety-Identifier"] = safetyIdentifier;
    }

    final ws = await WebSocket.connect(url.toString(), headers: headers);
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
    webSocket.close();
  }

  void _eventLoop() async {
    await for (final event in webSocket) {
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

  final WebSocket webSocket;

  @override
  void send(RealtimeEvent event) {
    if (serverEventsController.isClosed) {
      return;
    }

    webSocket.add(jsonEncode(event.toJson()));
    super.send(event);
  }
}
