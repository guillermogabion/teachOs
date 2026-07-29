import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:teacheros/ai/generation/ollama_llm_runner.dart';

class _FakeClient extends http.BaseClient {
  final List<http.BaseRequest> requests = [];
  final String body;

  _FakeClient({required this.body});

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request);
    return http.StreamedResponse(
      Stream.value(utf8.encode(body)),
      200,
      headers: {'content-type': 'application/x-ndjson'},
    );
  }
}

void main() {
  test('loadModel marks the runner as loaded when the model is available', () async {
    final fakeClient = _FakeClient(
      body: '{"models":[{"name":"llama3.2:latest"}]}',
    );
    final runner = OllamaLlmRunner(
      modelPath: 'llama3.2:latest',
      client: fakeClient,
    );

    await runner.loadModel();

    expect(runner.isLoaded, isTrue);
    expect(fakeClient.requests, hasLength(1));
  });
}
