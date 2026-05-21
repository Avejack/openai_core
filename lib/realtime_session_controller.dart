import 'dart:async';
import 'dart:convert';

import 'realtime.dart';
import 'responses.dart';

class RealtimeSessionException implements Exception {
  RealtimeSessionException(this.error);

  final RealtimeErrorInfo error;

  @override
  String toString() {
    return error.message;
  }
}

abstract class RealtimeSessionController {
  RealtimeSessionController({
    BaseRealtimeSession? session,
    BaseRealtimeSession? initialSession,
    List<RealtimeFunctionToolHandler>? initialTools,
  }) : _session = session {
    _sub = serverEvents.listen(_handleSessionEvents);
    if (initialTools != null) {
      for (final tool in initialTools) {
        if (_tools.containsKey(tool.metadata.name)) {
          throw new ArgumentError("duplicate tool ${tool.metadata.name}");
        }
        _tools[tool.metadata.name] = tool;
      }
    }

    _ready.future.then((_) async {
      try {
        if (initialSession != null) {
          await _sendInitialSessionUpdate(initialSession);
        }
        if (initialTools != null) {
          await _sendInitialSessionUpdate(RealtimeSession(tools: [...initialTools.map((t) => t.metadata)]));
        }
        if (!_initialConfigurationComplete.isCompleted) {
          _initialConfigurationComplete.complete();
        }
      } catch (err, stackTrace) {
        if (!_initialConfigurationComplete.isCompleted) {
          _initialConfigurationComplete.completeError(err, stackTrace);
        }
      }
    });
  }

  final Completer _ready = Completer();
  final Completer<void> _initialConfigurationComplete = Completer<void>();

  late final StreamSubscription _sub;

  Future<void> _sendInitialSessionUpdate(BaseRealtimeSession session) async {
    final updated = serverEvents.where((event) => event is SessionUpdatedEvent).first;
    send(SessionUpdateEvent(session: session));
    await updated;
  }

  void _handleSessionEvents(RealtimeEvent event) {
    if (event is SessionUpdatedEvent) {
      _session = event.session;
    } else if (event is SessionCreatedEvent) {
      _session = event.session;
      _ready.complete();
    }

    for (final handler in tools) {
      final h = handler.getHandler(event);
      if (h != null) {
        // Handle events async
        h(this);
      }
    }
  }

  BaseRealtimeSession? _session;
  BaseRealtimeSession? get session {
    return _session;
  }

  Future<void> get initialConfigurationComplete => _initialConfigurationComplete.future;

  final Map<String, RealtimeFunctionToolHandler> _tools = {};
  Iterable<RealtimeFunctionToolHandler> get tools {
    return _tools.values;
  }

  Future<void> addTools(List<RealtimeFunctionToolHandler> tools) async {
    await _ready;

    for (final tool in tools) {
      if (this._tools.containsKey(tool.metadata.name)) {
        throw new ArgumentError("tool ${tool.metadata.name} cannot be added is already attached");
      }
    }

    for (final tool in tools) {
      this._tools[tool.metadata.name] = tool;
    }
    updateSession(RealtimeSession(tools: [...this._tools.values.map((t) => t.metadata)]));
  }

  Future<void> removeTools(List<RealtimeFunctionToolHandler> tools) async {
    await _ready;

    for (final tool in tools) {
      if (!this._tools.containsKey(tool.metadata.name)) {
        throw new ArgumentError("tool ${tool.metadata.name} cannot be removed because it is not attached");
      }
    }

    for (final tool in tools) {
      this._tools.remove(tool.metadata.name);
    }

    updateSession(RealtimeSession(tools: [...this._tools.values.map((t) => t.metadata)]));
  }

  void updateSession(BaseRealtimeSession session) async {
    final event = SessionUpdateEvent(session: session);
    send(event);
  }

  void dispose() {
    _sub.cancel();
    serverEventsController.close();
  }

  final clientEventsController = StreamController<RealtimeEvent>.broadcast();
  final serverEventsController = StreamController<RealtimeEvent>.broadcast();

  Stream<RealtimeEvent> get clientEvents {
    return clientEventsController.stream;
  }

  Stream<RealtimeEvent> get serverEvents {
    return serverEventsController.stream;
  }

  void send(RealtimeEvent event) async {
    clientEventsController.sink.add(event);
  }
}

abstract class RealtimeToolHandler<TMetadata> {
  const RealtimeToolHandler({required this.metadata});

  final TMetadata metadata;

  Future<void> Function(RealtimeSessionController controller)? getHandler(RealtimeEvent e);
}

abstract class RealtimeFunctionToolHandler extends RealtimeToolHandler<RealtimeFunctionTool> {
  const RealtimeFunctionToolHandler({
    required super.metadata,
    this.autoCreateResponse = true,
  });

  /// Whether this handler should request a new response after sending the
  /// function call output.
  final bool autoCreateResponse;

  @override
  Future<void> Function(RealtimeSessionController controller)? getHandler(RealtimeEvent e) {
    switch (e) {
      case RealtimeResponseOutputItemDoneEvent(item: RealtimeFunctionCall()):
        return (controller) async {
          final item = e.item as RealtimeFunctionCall;
          if (item.name == metadata.name) {
            if (item.callId == null) {
              return;
            }
            try {
              final output = await _doCall(controller, item);
              controller.send(RealtimeConversationItemCreateEvent(item: output, previousItemId: item.id));
              if (autoCreateResponse) {
                controller.send(RealtimeResponseCreateEvent(response: RealtimeResponseOptions()));
              }
            } catch (err) {
              controller.send(RealtimeConversationItemCreateEvent(
                  item: RealtimeFunctionCallOutput(callId: item.callId!, output: "Error: ${err}", status: "incomplete"),
                  previousItemId: item.id));
              if (autoCreateResponse) {
                controller.send(RealtimeResponseCreateEvent(response: RealtimeResponseOptions()));
              }
            }
          }
        };
      default:
        return null;
    }
  }

  Future<RealtimeFunctionCallOutput> _doCall(RealtimeSessionController controller, RealtimeFunctionCall call) async {
    final result = await execute(controller, jsonDecode(call.arguments));
    return call.output(result);
  }

  Future<String> execute(RealtimeSessionController controller, Map<String, dynamic> arguments);
}

class RealtimeMcpToolHandler extends RealtimeToolHandler<RealtimeMcpTool> {
  const RealtimeMcpToolHandler({required super.metadata});

  @override
  Future<void> Function(RealtimeSessionController controller)? getHandler(RealtimeEvent e) {
    return switch (e) {
      (RealtimeResponseOutputItemDoneEvent evt) => switch (evt.item) {
          (RealtimeMcpApprovalRequest i) => (c) => onMcpApprovalRequest(c, i),
          _ => null,
        },
      (_) => null
    };
  }

  Future<bool> onDidRequestApproval(McpApprovalRequest request) async {
    return true;
  }

  Future<void> onMcpApprovalRequest(RealtimeSessionController controller, McpApprovalRequest request) async {
    controller.send(RealtimeConversationItemCreateEvent(
        item: RealtimeMcpApprovalResponse(approvalRequestId: request.id, approve: await onDidRequestApproval(request))));
  }
}
