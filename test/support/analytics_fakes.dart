import 'package:zeroboard/core/utilities/result.dart';
import 'package:zeroboard/features/analytics/domain/analytics_service.dart';
import 'package:zeroboard/features/projects/domain/project.dart';
import 'package:zeroboard/core/services/connectivity_gateway.dart';

/// Connection that never changes.
class FakeConnectivity implements ConnectivityGateway {
  FakeConnectivity({this.online = true});

  bool online;

  @override
  Future<bool> check() async => online;

  @override
  Stream<bool> get changes => const Stream<bool>.empty();
}

class FakeAnalyticsPrefs implements AnalyticsPrefsStore {
  AnalyticsPrefs value = const AnalyticsPrefs(installId: 'install-1', consent: true);

  @override
  Future<AnalyticsPrefs> load() async => value;

  @override
  Future<void> save(AnalyticsPrefs prefs) async => value = prefs;
}

class FakeAnalyticsStore implements AnalyticsStore {
  Map<String, DayUsage> days = {};
  Map<String, String> sent = {};
  List<ProjectSnapshot> items = [];

  @override
  Future<Map<String, DayUsage>> usage() async => Map.of(days);

  @override
  Future<void> saveUsage(Map<String, DayUsage> d) async => days = {...days, ...d};

  @override
  Future<List<ProjectSnapshot>> projects() async => items;

  @override
  Future<Map<String, String>> sentFacts() async => Map.of(sent);

  @override
  Future<void> saveSentFacts(Map<String, String> s) async => sent = Map.of(s);

  @override
  Future<void> clear() async {
    days = {};
    sent = {};
  }
}

class FakeAnalyticsUploader implements AnalyticsUploader {
  final List<Map<String, Object?>> batches = [];
  bool configured = true;
  Result<void> answer = const Ok(null);

  @override
  bool get isConfigured => configured;

  @override
  Future<Result<void>> send(Map<String, Object?> batch) async {
    batches.add(batch);
    return answer;
  }
}

