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
