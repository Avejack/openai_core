import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

import '../lib/audio.dart';
import '../lib/openai_client.dart';
import '../lib/realtime.dart';
import '../lib/realtime_session_controller.dart';
import '../lib/responses.dart';

class _TestRealtimeSessionController extends RealtimeSessionController {
  _TestRealtimeSessionController({super.initialSession});

  final sent = <RealtimeEvent>[];

  @override
  void send(RealtimeEvent event) {
    sent.add(event);
    super.send(event);
  }
}

class _LookupRealtimeFunctionToolHandler extends RealtimeFunctionToolHandler {
  const _LookupRealtimeFunctionToolHandler({
    bool autoCreateResponse = true,
  }) : super(
          metadata: const RealtimeFunctionTool(
            name: 'lookup',
            description: 'Lookup test data',
          ),
          autoCreateResponse: autoCreateResponse,
        );

  @override
  Future<String> execute(
    RealtimeSessionController controller,
    Map<String, dynamic> arguments,
  ) async {
    return 'ok';
  }
}

void main() {
  test(
      'RealtimeSessionAudioInput omits nullable fields unless explicitly disabled',
      () {
    final input =
        RealtimeSessionAudioInput(format: const AudioFormatPcm()).toJson();

    expect(input, contains('format'));
    expect(input, isNot(contains('noise_reduction')));
    expect(input, isNot(contains('transcription')));
    expect(input, isNot(contains('turn_detection')));
  });

  test('RealtimeSessionAudioInput serializes explicit null fields', () {
    final input = RealtimeSessionAudioInput(
      noiseReduction: const NoiseReduction.disabled(),
      transcription: const InputAudioTranscription.disabled(),
      turnDetection: const TurnDetection.disabled(),
    ).toJson();

    expect(input, containsPair('noise_reduction', null));
    expect(input, containsPair('transcription', null));
    expect(input, containsPair('turn_detection', null));
  });

  test(
      'createRealtimeClientSecret can explicitly disable GA audio input fields',
      () async {
    late Map<String, dynamic> requestBody;
    final client = OpenAIClient(
      apiKey: 'test-key',
      httpClient: MockClient((request) async {
        requestBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'value': 'ek_test',
            'expires_at': 123,
            'session': {
              'type': 'realtime',
              'object': 'realtime.session',
              'id': 'sess_test',
              'audio': {
                'input': {
                  'noise_reduction': null,
                  'transcription': null,
                  'turn_detection': null,
                }
              }
            },
          }),
          200,
        );
      }),
    );

    await client.createRealtimeClientSecret(
      model: RealtimeModel.gptRealtime.toJson(),
      include: const ['item.input_audio_transcription.logprobs'],
      inputAudioNoiseReduction: const NoiseReduction.disabled(),
      inputAudioTranscription: const InputAudioTranscription.disabled(),
      turnDetection: const TurnDetection.disabled(),
    );

    final session = requestBody['session'] as Map<String, dynamic>;
    final audio = session['audio'] as Map<String, dynamic>;
    final input = audio['input'] as Map<String, dynamic>;

    expect(session['include'],
        equals(['item.input_audio_transcription.logprobs']));
    expect(input, containsPair('noise_reduction', null));
    expect(input, containsPair('transcription', null));
    expect(input, containsPair('turn_detection', null));

    client.close();
  });

  test('response.created parses as server event with response payload', () {
    final event = RealtimeEvent.fromJson({
      'type': 'response.created',
      'event_id': 'evt_test',
      'response': {
        'id': 'resp_test',
        'object': 'realtime.response',
        'status': 'in_progress',
      },
    });

    expect(event, isA<RealtimeResponseCreatedEvent>());
    final created = event as RealtimeResponseCreatedEvent;
    expect(created.response.id, equals('resp_test'));
  });

  test('response.create accepts bare documented shape', () {
    final event = RealtimeEvent.fromJson({'type': 'response.create'});

    expect(event, isA<RealtimeResponseCreateEvent>());
    expect((event as RealtimeResponseCreateEvent).response, isNull);
    expect(event.toJson(), equals({'type': 'response.create'}));
  });

  test('RealtimeEvent preserves unknown event payloads', () {
    final event = RealtimeEvent.fromJson({
      'type': 'server.future_event',
      'value': 42,
    });

    expect(event, isA<RealtimeUnknownEvent>());
    expect(event.toJson(), containsPair('value', 42));
  });

  test('RealtimeMessageContent supports input_image', () {
    final content = RealtimeMessageContent.fromJson({
      'type': 'input_image',
      'image_url': 'https://example.test/image.png',
      'detail': 'high',
    });

    expect(content, isA<RealtimeInputImage>());
    expect(content.toJson(), {
      'type': 'input_image',
      'image_url': 'https://example.test/image.png',
      'detail': 'high',
    });
  });

  test('RealtimeResponseUsage allows partial usage payloads', () {
    final usage = RealtimeResponseUsage.fromJson({
      'input_tokens': 12,
    });

    expect(usage.totalTokens, isNull);
    expect(usage.inputTokens, equals(12));
    expect(usage.outputTokens, isNull);
    expect(usage.toJson(), equals({'input_tokens': 12}));
  });

  test('RealtimeResponseUsage allows partial token detail payloads', () {
    final usage = RealtimeResponseUsage.fromJson({
      'input_token_details': {
        'audio_tokens': 7,
        'cached_tokens_details': {
          'text_tokens': 3,
        },
      },
      'output_token_details': {
        'audio_tokens': 11,
      },
    });

    expect(usage.inputTokenDetails?.audioTokens, equals(7));
    expect(usage.inputTokenDetails?.textTokens, isNull);
    expect(usage.inputTokenDetails?.cachedTokensDetails?.textTokens, equals(3));
    expect(usage.inputTokenDetails?.cachedTokensDetails?.audioTokens, isNull);
    expect(usage.outputTokenDetails?.audioTokens, equals(11));
    expect(usage.outputTokenDetails?.textTokens, isNull);
    expect(usage.toJson(), {
      'input_token_details': {
        'audio_tokens': 7,
        'cached_tokens_details': {
          'text_tokens': 3,
        },
      },
      'output_token_details': {
        'audio_tokens': 11,
      },
    });
  });

  test('CreateRealtimeClientSecretResponse parses top-level session shape', () {
    final parsed = CreateRealtimeClientSecretResponse.fromJson({
      'id': 'sess_test',
      'object': 'realtime.session',
      'model': 'gpt-realtime-2',
      'include': ['item.input_audio_transcription.logprobs'],
      'client_secret': {
        'value': 'ek_test',
        'expires_at': 123,
      },
    });

    final session = parsed.session as RealtimeSession;
    expect(parsed.value, equals('ek_test'));
    expect(parsed.expiresAt, equals(123));
    expect(session.id, equals('sess_test'));
    expect(
        session.include, equals(['item.input_audio_transcription.logprobs']));
  });

  test('RealtimeSession serializes include and omits server-only id', () {
    final session = RealtimeSession(
      id: 'sess_test',
      include: const ['item.input_audio_transcription.logprobs'],
    );

    expect(session.toJson(), isNot(contains('id')));
    expect(session.toJson(),
        containsPair('include', ['item.input_audio_transcription.logprobs']));
  });

  test('createRealtimeClientSecret keeps nullable GA fields omitted by default',
      () async {
    late Map<String, dynamic> requestBody;
    final client = OpenAIClient(
      apiKey: 'test-key',
      httpClient: MockClient((request) async {
        requestBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'value': 'ek_test',
            'expires_at': 123,
            'session': {
              'type': 'transcription',
              'object': 'realtime.transcription_session',
              'id': 'sess_test',
              'audio': {
                'input': {
                  'format': {'type': 'audio/pcm', 'rate': 24000},
                }
              }
            },
          }),
          200,
        );
      }),
    );

    await client.createRealtimeClientSecret(
      sessionType: 'transcription',
      inputAudioFormat: const AudioFormatPcm(),
      inputAudioTranscription:
          const InputAudioTranscription(model: AudioModel.gptRealtimeWhisper),
    );

    final session = requestBody['session'] as Map<String, dynamic>;
    final audio = session['audio'] as Map<String, dynamic>;
    final input = audio['input'] as Map<String, dynamic>;

    expect(input, contains('format'));
    expect(input, contains('transcription'));
    expect(input, isNot(contains('noise_reduction')));
    expect(input, isNot(contains('turn_detection')));

    client.close();
  });

  test('InputAudioTranscription supports realtime whisper delay', () {
    const transcription = InputAudioTranscription(
      model: AudioModel.gptRealtimeWhisper,
      language: 'en',
      delay: InputAudioTranscriptionDelay.low,
    );

    expect(transcription.toJson(), {
      'model': 'gpt-realtime-whisper',
      'language': 'en',
      'delay': 'low',
    });

    final parsed = InputAudioTranscription.fromJson({
      'model': 'gpt-realtime-whisper',
      'language': 'en',
      'delay': 'xhigh',
    });

    expect(parsed.model, equals(AudioModel.gptRealtimeWhisper));
    expect(parsed.delay, equals(InputAudioTranscriptionDelay.xhigh));
  });

  test('InputAudioTranscription omits unsupported whisper prompt', () {
    const whisper = InputAudioTranscription(
      model: AudioModel.gptRealtimeWhisper,
      language: 'en',
      prompt: 'Keywords: metoprolol',
    );
    const transcribe = InputAudioTranscription(
      model: AudioModel.gpt4oTranscribe,
      language: 'en',
      prompt: 'Keywords: metoprolol',
    );

    expect(whisper.toJson(), {
      'model': 'gpt-realtime-whisper',
      'language': 'en',
    });
    expect(transcribe.toJson(), containsPair('prompt', 'Keywords: metoprolol'));
  });

  test('session events parse transcription sessions', () {
    final created = RealtimeEvent.fromJson({
      'type': 'session.created',
      'event_id': 'evt_test',
      'session': {
        'type': 'transcription',
        'object': 'realtime.transcription_session',
        'id': 'sess_test',
        'audio': {
          'input': {
            'format': {'type': 'audio/pcm', 'rate': 24000},
            'transcription': {
              'model': 'gpt-realtime-whisper',
              'delay': 'medium',
            },
          },
        },
      },
    });

    expect(created, isA<SessionCreatedEvent>());
    final session = (created as SessionCreatedEvent).session;
    expect(session, isA<RealtimeTranscriptionSession>());
    final transcriptionSession = session as RealtimeTranscriptionSession;
    expect(transcriptionSession.audio?.input?.transcription?.model,
        equals(AudioModel.gptRealtimeWhisper));
    expect(transcriptionSession.audio?.input?.transcription?.delay,
        equals(InputAudioTranscriptionDelay.medium));
  });

  test('realtime reasoning and parallel tool call options serialize', () {
    final session = RealtimeSession(
      model: RealtimeModel.gptRealtime2,
      reasoning: const RealtimeReasoningOptions(effort: ReasoningEffort.low),
      parallelToolCalls: true,
    );

    expect(session.toJson(), containsPair('model', 'gpt-realtime-2'));
    expect(session.toJson(), containsPair('parallel_tool_calls', true));
    expect(session.toJson()['reasoning'], equals({'effort': 'low'}));

    final response = RealtimeResponseOptions(
      reasoning: const RealtimeReasoningOptions(effort: ReasoningEffort.high),
      parallelToolCalls: false,
    );

    expect(response.toJson(), containsPair('parallel_tool_calls', false));
    expect(response.toJson()['reasoning'], equals({'effort': 'high'}));
  });

  test('realtime output_modalities must be audio-only or text-only', () {
    expect(
      () => RealtimeSession(
          outputModalities: const [Modality.audio, Modality.text]),
      throwsArgumentError,
    );
    expect(
      () =>
          RealtimeResponseOptions(outputModalities: const [Modality('video')]),
      throwsArgumentError,
    );

    expect(
      RealtimeSession(outputModalities: const [Modality.audio])
          .toJson()['output_modalities'],
      equals(['audio']),
    );
    expect(
      RealtimeResponseOptions(outputModalities: const [Modality.text])
          .toJson()['output_modalities'],
      equals(['text']),
    );
  });

  test(
      'realtime client helpers reject invalid output_modalities before sending',
      () async {
    final client = OpenAIClient(
      apiKey: 'test-key',
      httpClient: MockClient((request) async {
        fail('request should not be sent with invalid output_modalities');
      }),
    );

    await expectLater(
      client.createRealtimeClientSecret(
        outputModalities: const [Modality.audio, Modality.text],
      ),
      throwsArgumentError,
    );
    await expectLater(
      client.createRealtimeClientSecret(
        sessionJson: {
          'type': 'realtime',
          'output_modalities': ['audio', 'text'],
        },
      ),
      throwsArgumentError,
    );
    await expectLater(
      client.createCall(
        sdp: 'v=0',
        outputModalities: const [Modality.audio, Modality.text],
      ),
      throwsArgumentError,
    );

    client.close();
  });

  test('createRealtimeClientSecret includes reasoning and parallel_tool_calls',
      () async {
    late Map<String, dynamic> requestBody;
    final client = OpenAIClient(
      apiKey: 'test-key',
      httpClient: MockClient((request) async {
        requestBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'value': 'ek_test',
            'expires_at': 123,
            'session': {
              'type': 'realtime',
              'object': 'realtime.session',
              'id': 'sess_test',
              'model': 'gpt-realtime-2',
              'parallel_tool_calls': true,
              'reasoning': {'effort': 'low'},
            },
          }),
          200,
        );
      }),
    );

    final secret = await client.createRealtimeClientSecret(
      model: RealtimeModel.gptRealtime2.toJson(),
      parallelToolCalls: true,
      reasoning: const RealtimeReasoningOptions(effort: ReasoningEffort.low),
    );

    final session = requestBody['session'] as Map<String, dynamic>;
    expect(session['parallel_tool_calls'], isTrue);
    expect(session['reasoning'], equals({'effort': 'low'}));
    expect((secret.session as RealtimeSession).reasoning?.effort,
        equals(ReasoningEffort.low));

    client.close();
  });

  test('function call arguments done preserves function name', () {
    final event = RealtimeEvent.fromJson({
      'type': 'response.function_call_arguments.done',
      'event_id': 'evt_test',
      'response_id': 'resp_test',
      'item_id': 'item_test',
      'output_index': 0,
      'call_id': 'call_test',
      'name': 'lookup',
      'arguments': '{}',
    }) as RealtimeResponseFunctionCallArgumentsDoneEvent;

    expect(event.name, equals('lookup'));
    expect(event.toJson(), containsPair('name', 'lookup'));
  });

  test('retention-ratio truncation supports post-instructions token limit', () {
    const truncation = RealtimeTruncationRatio(
      ratio: 0.5,
      tokenLimits: RealtimeTruncationTokenLimits(postInstructions: 12000),
    );

    expect(truncation.toJson(), {
      'type': 'retention_ratio',
      'retention_ratio': 0.5,
      'token_limits': {'post_instructions': 12000},
    });

    final parsed = RealtimeTruncation.fromJson({
      'type': 'retention_ratio',
      'retention_ratio': 0.75,
      'token_limits': {'post_instructions': 8000},
    }) as RealtimeTruncationRatio;

    expect(parsed.ratio, equals(0.75));
    expect(parsed.tokenLimits?.postInstructions, equals(8000));
  });

  test('realtime model validators keep translation models on dedicated APIs',
      () {
    expect(
      () =>
          validateRealtimeConversationModel(RealtimeModel.gptRealtimeTranslate),
      throwsArgumentError,
    );
    expect(
      () => validateRealtimeConversationModel(RealtimeModel.gptRealtimeWhisper),
      throwsArgumentError,
    );
    expect(
      () => validateRealtimeTranslationModel(RealtimeModel.gptRealtime2),
      throwsArgumentError,
    );
    expect(
      () =>
          validateRealtimeTranslationModel(RealtimeModel.gptRealtimeTranslate),
      returnsNormally,
    );
    expect(
      () =>
          validateRealtimeTranscriptionModel(RealtimeModel.gptRealtimeWhisper),
      returnsNormally,
    );
    expect(
      () => validateRealtimeTranscriptionModel(RealtimeModel.gptRealtime2),
      throwsArgumentError,
    );
  });

  test('initial session configuration waits for session.updated', () async {
    final controller = _TestRealtimeSessionController(
      initialSession: RealtimeTranscriptionSession(
        audio: RealtimeSessionAudio(
          input: RealtimeSessionAudioInput(
            transcription: const InputAudioTranscription(
                model: AudioModel.gptRealtimeWhisper),
          ),
        ),
      ),
    );
    addTearDown(controller.dispose);

    final initialUpdate = controller.clientEvents.firstWhere(
      (event) => event is SessionUpdateEvent,
    );
    controller.serverEventsController.add(
      SessionCreatedEvent(
        eventId: 'evt_created',
        session: RealtimeSession(id: 'sess_test'),
      ),
    );

    final update = await initialUpdate.timeout(const Duration(seconds: 1))
        as SessionUpdateEvent;
    expect(update.session, isA<RealtimeTranscriptionSession>());

    var completed = false;
    controller.initialConfigurationComplete.then((_) {
      completed = true;
    });
    await Future<void>.delayed(Duration.zero);
    expect(completed, isFalse);

    controller.serverEventsController.add(
      SessionUpdatedEvent(
        eventId: 'evt_updated',
        session: update.session,
      ),
    );

    await controller.initialConfigurationComplete.timeout(
      const Duration(seconds: 1),
    );
    await Future<void>.delayed(Duration.zero);
    expect(completed, isTrue);
  });

  test('Realtime function tool parameters are optional', () {
    final tool = RealtimeFunctionTool.fromJson({
      'type': 'function',
      'name': 'lookup',
    });

    expect(tool.parameters, isNull);
    expect(tool.toJson(), {
      'type': 'function',
      'name': 'lookup',
    });
  });

  test('ToolChoice parses realtime function choice shape', () {
    final choice = ToolChoice.fromJson({
      'type': 'function',
      'name': 'lookup',
    });

    expect(choice, isA<ToolChoiceFunction>());
    expect(choice.toJson(), {'type': 'function', 'name': 'lookup'});
  });

  test('Realtime function call accepts missing optional call_id', () {
    final item = RealtimeConversationItem.fromJson({
      'type': 'function_call',
      'name': 'lookup',
      'arguments': '{}',
    }) as RealtimeFunctionCall;

    expect(item.callId, isNull);
    expect(item.toJson(), isNot(contains('call_id')));
    expect(() => item.output('ok'), throwsStateError);
  });

  test('Realtime function tool auto-requests a response by default', () async {
    final controller = _TestRealtimeSessionController();
    const tool = _LookupRealtimeFunctionToolHandler();
    final handler = tool.getHandler(
      RealtimeResponseOutputItemDoneEvent(
        eventId: 'evt_done',
        responseId: 'resp_test',
        outputIndex: 0,
        item: RealtimeFunctionCall(
          id: 'item_call',
          name: 'lookup',
          arguments: '{}',
          callId: 'call_test',
          status: 'completed',
        ),
      ),
    );

    await handler!(controller);

    expect(controller.sent, hasLength(2));
    expect(controller.sent[0], isA<RealtimeConversationItemCreateEvent>());
    expect(controller.sent[1], isA<RealtimeResponseCreateEvent>());
  });

  test('Realtime function tool can leave response creation to the caller',
      () async {
    final controller = _TestRealtimeSessionController();
    const tool = _LookupRealtimeFunctionToolHandler(autoCreateResponse: false);
    final handler = tool.getHandler(
      RealtimeResponseOutputItemDoneEvent(
        eventId: 'evt_done',
        responseId: 'resp_test',
        outputIndex: 0,
        item: RealtimeFunctionCall(
          id: 'item_call',
          name: 'lookup',
          arguments: '{}',
          callId: 'call_test',
          status: 'completed',
        ),
      ),
    );

    await handler!(controller);

    expect(controller.sent, hasLength(1));
    expect(controller.sent.single, isA<RealtimeConversationItemCreateEvent>());
  });

  test('Realtime response input supports top-level item references', () {
    final item = RealtimeConversationItem.fromJson({
      'type': 'item_reference',
      'id': 'item_123',
    });
    final response = RealtimeResponseOptions(input: [item]);

    expect(item, isA<RealtimeItemReference>());
    expect(response.toJson()['input'], [
      {'type': 'item_reference', 'id': 'item_123'}
    ]);
  });

  test('RealtimeEvent no longer maps beta response event names to GA classes',
      () {
    for (final type in const [
      'response.output_item.created',
      'response.text.delta',
      'response.text.done',
      'response.audio.delta',
      'response.audio.done',
      'response.audio_transcript.delta',
      'response.audio_transcript.done',
    ]) {
      final event = RealtimeEvent.fromJson({'type': type});

      expect(event, isA<RealtimeUnknownEvent>(), reason: type);
      expect(event.toJson()['type'], equals(type));
    }
  });

  test('standard realtime client secrets reject translation session payloads',
      () async {
    final client = OpenAIClient(
      apiKey: 'test-key',
      httpClient: MockClient((request) async {
        fail('request should not be sent for a translation session');
      }),
    );

    expect(
      () => client.createRealtimeClientSecret(
        model: RealtimeModel.gptRealtimeTranslate.toJson(),
      ),
      throwsArgumentError,
    );
    expect(
      () => client.createRealtimeClientSecret(
        sessionJson: {'type': 'translation'},
      ),
      throwsArgumentError,
    );

    client.close();
  });

  test(
      'createRealtimeTranslationClientSecret uses dedicated endpoint and safety header',
      () async {
    late Uri requestUrl;
    late Map<String, String> requestHeaders;
    late Map<String, dynamic> requestBody;
    final client = OpenAIClient(
      apiKey: 'test-key',
      httpClient: MockClient((request) async {
        requestUrl = request.url;
        requestHeaders = request.headers;
        requestBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'value': 'ek_test',
            'expires_at': 123,
            'session': {
              'type': 'translation',
              'id': 'sess_test',
              'expires_at': 123,
              'model': 'gpt-realtime-translate',
              'audio': {
                'input': {
                  'transcription': {'model': 'gpt-realtime-whisper'},
                  'noise_reduction': null,
                },
                'output': {'language': 'es'},
              },
            },
          }),
          200,
        );
      }),
    );

    final secret = await client.createRealtimeTranslationClientSecret(
      expiresAfterSeconds: 600,
      safetyIdentifier: 'user_hash',
      inputAudioNoiseReduction: const NoiseReduction.disabled(),
      inputAudioTranscription:
          const InputAudioTranscription(model: AudioModel.gptRealtimeWhisper),
      outputLanguage: 'es',
    );

    expect(requestUrl.path, equals('/v1/realtime/translations/client_secrets'));
    expect(requestHeaders['OpenAI-Safety-Identifier'], equals('user_hash'));
    expect(requestBody['expires_after'],
        equals({'anchor': 'created_at', 'seconds': 600}));
    expect(requestBody['session'], {
      'model': 'gpt-realtime-translate',
      'audio': {
        'input': {
          'noise_reduction': null,
          'transcription': {'model': 'gpt-realtime-whisper'},
        },
        'output': {'language': 'es'},
      },
    });

    final session = secret.session as RealtimeTranslationSession;
    expect(secret.value, equals('ek_test'));
    expect(session.id, equals('sess_test'));
    expect(session.expiresAt, equals(123));
    expect(session.model, equals(RealtimeModel.gptRealtimeTranslate));
    expect(session.audio?.output?.language, equals('es'));

    client.close();
  });

  test('translation session events use dedicated event shapes', () {
    final update = SessionUpdateEvent(
      session: RealtimeTranslationSession(
        audio: RealtimeSessionAudio(
          output: const RealtimeSessionAudioOutput(language: 'es'),
        ),
      ),
    );

    expect(update.toJson(), {
      'type': 'session.update',
      'session': {
        'audio': {
          'output': {'language': 'es'},
        },
      },
    });

    final append = TranslationInputAudioBufferAppendEvent(audioB64: 'AAAA');
    expect(append.toJson(), {
      'type': 'session.input_audio_buffer.append',
      'audio': 'AAAA',
    });

    final outputAudio = RealtimeEvent.fromJson({
      'type': 'session.output_audio.delta',
      'event_id': 'evt_test',
      'delta': 'AAAA',
      'elapsed_ms': 1200,
      'sample_rate': 24000,
      'channels': 1,
      'format': 'pcm16',
    }) as TranslationOutputAudioDeltaEvent;
    expect(outputAudio, isA<TranslationOutputAudioDeltaEvent>());
    expect(outputAudio.elapsedMs, equals(1200));
    expect(outputAudio.sampleRate, equals(24000));
    expect(outputAudio.channels, equals(1));
    expect(outputAudio.format, equals('pcm16'));

    final outputTranscript = RealtimeEvent.fromJson({
      'type': 'session.output_transcript.delta',
      'event_id': 'evt_text',
      'delta': 'hola',
      'elapsed_ms': 1400,
    }) as TranslationOutputTranscriptDeltaEvent;
    expect(outputTranscript.elapsedMs, equals(1400));

    final close = RealtimeEvent.fromJson({'type': 'session.close'});
    expect(close, isA<TranslationSessionCloseEvent>());
  });
}
