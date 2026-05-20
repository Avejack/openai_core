import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

import '../lib/audio.dart';
import '../lib/openai_client.dart';
import '../lib/realtime.dart';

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
          const InputAudioTranscription(model: AudioModel.whisper1),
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
}
