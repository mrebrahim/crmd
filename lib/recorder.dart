import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

/// A recording, and whether WhatsApp takes it as a voice note rather than as
/// an audio file.
typedef Recording = ({String name, String mime, Uint8List bytes, bool voice});

/// Records what the user says, for sending from inside the app.
class Recorder {
  final _recorder = AudioRecorder();
  bool _opus = false;

  /// False when the user refused the microphone. WhatsApp's voice notes are
  /// [opus]; Messenger and Instagram want AAC, and so does Android before 10.
  Future<bool> start({required bool opus}) async {
    if (!await _recorder.hasPermission()) return false;
    _opus = opus && await _recorder.isEncoderSupported(AudioEncoder.opus);
    final folder = await getTemporaryDirectory();
    await _recorder.start(
      RecordConfig(
        encoder: _opus ? AudioEncoder.opus : AudioEncoder.aacLc,
        sampleRate: _opus ? 48000 : 44100,
        bitRate: 32000,
        numChannels: 1,
      ),
      path: '${folder.path}/voice.${_opus ? 'ogg' : 'm4a'}',
    );
    return true;
  }

  Future<Recording?> stop() async {
    final path = await _recorder.stop();
    if (path == null) return null;
    final file = File(path);
    final bytes = await file.readAsBytes();
    await file.delete();
    return bytes.isEmpty
        ? null
        : (
            name: _opus ? 'voice.ogg' : 'voice.m4a',
            mime: _opus ? 'audio/ogg; codecs=opus' : 'audio/mp4',
            bytes: bytes,
            voice: _opus,
          );
  }

  /// Throws it away.
  Future<void> cancel() => _recorder.cancel();

  Future<void> dispose() => _recorder.dispose();
}
