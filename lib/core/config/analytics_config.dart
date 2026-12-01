/// Address that receives the anonymous usage batches (HTTP POST, JSON).
/// Empty means "not configured": statistics are still counted on the device
/// but nothing is ever sent. Set it at build time with
/// `--dart-define=ZB_ANALYTICS_URL=https://your-server/api/telemetry`.
const String analyticsUrl = String.fromEnvironment('ZB_ANALYTICS_URL');

/// Optional key sent in the `X-Api-Key` header
/// (`--dart-define=ZB_ANALYTICS_KEY=...`).
const String analyticsApiKey = String.fromEnvironment('ZB_ANALYTICS_KEY');

/// Version of the batch format (the server reads it from `schema`).
const int analyticsSchema = 1;

/// Shortest time between two automatic uploads.
const Duration analyticsMinInterval = Duration(hours: 1);
