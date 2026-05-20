import 'dart:convert';

import 'audio.dart';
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

  Future<WebsocketRealtimeSessionController> createRealtimeTranscriptionWebsocket({
    required String token,
    RealtimeModel model = RealtimeModel.gptRealtimeWhisper,
    String? orgId,
    String? projectId,
    String? safetyIdentifier,
    AudioFormat? inputAudioFormat,
    NoiseReduction? inputAudioNoiseReduction,
    InputAudioTranscription? inputAudioTranscription = const InputAudioTranscription(model: AudioModel.gptRealtimeWhisper),
    List<String>? include,
    Duration configurationTimeout = const Duration(seconds: 30),
  }) async {
    validateRealtimeTranscriptionModel(model);
    if (safetyIdentifier != null) {
      throw UnsupportedError(
        'Browser WebSockets cannot send OpenAI-Safety-Identifier. Bind it when creating the transcription client secret on the server.',
      );
    }

    final url = baseUrl.resolve("realtime").replace(
      scheme: baseUrl.scheme.replaceFirst("http", "ws"),
      queryParameters: {"model": model.toJson()},
    );

    final ws = await WebSocketChannel.connect(url, protocols: [
      "realtime",
      "openai-insecure-api-key." + token,
      if (orgId != null) "openai-organization." + orgId,
      if (projectId != null) "openai-project." + projectId,
    ]);

    final controller = WebsocketRealtimeSessionController(
      webSocket: ws,
      initialSession: RealtimeTranscriptionSession(
        include: include,
        audio: RealtimeSessionAudio(
          input: RealtimeSessionAudioInput(
            format: inputAudioFormat,
            noiseReduction: inputAudioNoiseReduction,
            transcription: inputAudioTranscription,
          ),
        ),
      ),
    );
    try {
      await controller.initialConfigurationComplete.timeout(configurationTimeout);
      return controller;
    } catch (_) {
      controller.dispose();
      rethrow;
    }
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
  WebsocketRealtimeSessionController({required this.webSocket, super.initialTools, super.initialSession}) {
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

  Future<TranslationSessionClosedEvent> closeTranslationSession({
    String? eventId,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final closed = serverEvents.where((event) => event is TranslationSessionClosedEvent).cast<TranslationSessionClosedEvent>().first;
    send(TranslationSessionCloseEvent(eventId: eventId));
    try {
      return await closed.timeout(timeout);
    } finally {
      dispose();
    }
  }

  @override
  void send(RealtimeEvent event) {
    webSocket.sink.add(jsonEncode(event.toJson()));
    super.send(event);
  }
}
