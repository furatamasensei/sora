// The UI's view of Sora. The state lives in Rust (rinf: Rust owns the business logic and sends snapshots); the
// platform `Engine` turns those signals into Dart values, and this cubit hands widgets an immutable snapshot each
// time it changes. Commands (start, grant a permission, settings) go to `engine` directly.
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../ui/voice/voice_ring.dart';
import '../engine/engine.dart';

class EngineState extends Equatable {
  const EngineState({
    this.view,
    this.ringState = VoiceRingState.idle,
    this.devices = const [],
    this.capabilities = const [],
    this.blocked = '',
    this.glassesListening = false,
    this.showHeard = false,
    this.speaking = false,
    this.linkText = '',
    this.revision = 0,
  });

  /// Rust's latest snapshot (null before the first one).
  final SoraView? view;
  final VoiceRingState ringState;
  final List<DeviceStatus> devices;
  final List<Capability> capabilities;
  final String blocked;
  final bool glassesListening;
  final bool showHeard;
  final bool speaking;
  final String linkText;

  /// Bumped on every change, so a snapshot whose values look the same still rebuilds what reads the engine.
  final int revision;

  /// The permissions still to ask for, in onboarding order.
  List<String> get setupSteps => [
    for (final c in capabilities)
      // Google Calendar is an integration (Integrations page), not an onboarding step
      if ((c.state == CapState.needsPermission || c.state == CapState.denied) && c.id != 'Kalender') c.id,
  ];

  @override
  List<Object?> get props => [view, ringState, devices, capabilities, blocked, glassesListening, showHeard, speaking, linkText, revision];
}

class EngineCubit extends Cubit<EngineState> {
  EngineCubit(this.engine) : super(const EngineState()) {
    engine.addListener(_changed);
    _changed();
  }

  /// For commands; reads go through the state.
  final Engine engine;

  void _changed() {
    if (isClosed) return;
    emit(
      EngineState(
        view: engine.view,
        ringState: engine.ringState,
        devices: engine.devices,
        capabilities: engine.capabilities,
        blocked: engine.blocked,
        glassesListening: engine.glassesListening,
        showHeard: engine.showHeard,
        speaking: engine.speaking,
        linkText: engine.linkText,
        revision: state.revision + 1,
      ),
    );
  }

  @override
  Future<void> close() {
    engine.removeListener(_changed);
    return super.close();
  }
}
