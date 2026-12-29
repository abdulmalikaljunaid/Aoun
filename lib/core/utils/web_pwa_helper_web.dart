import 'dart:js_interop';
import 'dart:js_interop_unsafe';

const String _dismissStorageKey = 'aoun_ios_pwa_dismissed_at';
const int _sevenDaysMs = 7 * 24 * 60 * 60 * 1000;

@JS('window')
external JSObject get _window;

@JS('navigator')
external JSObject get _navigator;

bool _isIosDevice() {
  try {
    final ua = (_navigator.getProperty<JSAny?>('userAgent'.toJS) as JSString?)
            ?.toDart ??
        '';
    final platform =
        (_navigator.getProperty<JSAny?>('platform'.toJS) as JSString?)
                ?.toDart ??
            '';
    final maxTouchPoints =
        (_navigator.getProperty<JSAny?>('maxTouchPoints'.toJS) as JSNumber?)
                ?.toDartInt ??
            0;

    final isIosUa = RegExp(r'iPhone|iPad|iPod', caseSensitive: false).hasMatch(ua);
    final isIpadOsDesktopUa = platform == 'MacIntel' && maxTouchPoints > 1;
    return isIosUa || isIpadOsDesktopUa;
  } catch (_) {
    return false;
  }
}

bool _isStandaloneMode() {
  try {
    final navStandalone =
        (_navigator.getProperty<JSAny?>('standalone'.toJS) as JSBoolean?)
                ?.toDart ??
            false;
    if (navStandalone) return true;

    final mq = _window.callMethod<JSObject?>(
      'matchMedia'.toJS,
      '(display-mode: standalone)'.toJS,
    );
    final matches =
        (mq?.getProperty<JSAny?>('matches'.toJS) as JSBoolean?)?.toDart ?? false;
    return matches;
  } catch (_) {
    return false;
  }
}

bool _isDismissedRecently() {
  try {
    final storage = _window.getProperty<JSObject?>('localStorage'.toJS);
    if (storage == null) return false;
    final raw = storage.callMethod<JSAny?>(
      'getItem'.toJS,
      _dismissStorageKey.toJS,
    );
    if (raw == null) return false;
    final dismissedAt = int.tryParse((raw as JSString).toDart);
    if (dismissedAt == null) return false;
    final elapsed = DateTime.now().millisecondsSinceEpoch - dismissedAt;
    return elapsed >= 0 && elapsed < _sevenDaysMs;
  } catch (_) {
    return false;
  }
}

/// Returns true ONLY when:
/// 1. Device is iOS (iPhone / iPad)
/// 2. App is NOT already running in standalone mode
/// 3. User has NOT dismissed the guide within the last 7 days
bool shouldShowIosPwaInstallPrompt() {
  return _isIosDevice() && !_isStandaloneMode() && !_isDismissedRecently();
}

/// Saves the dismissal timestamp in browser `localStorage` for 7 days.
void dismissIosPwaInstallPrompt() {
  try {
    final storage = _window.getProperty<JSObject?>('localStorage'.toJS);
    storage?.callMethod<JSAny?>(
      'setItem'.toJS,
      _dismissStorageKey.toJS,
      DateTime.now().millisecondsSinceEpoch.toString().toJS,
    );
  } catch (_) {}
}
