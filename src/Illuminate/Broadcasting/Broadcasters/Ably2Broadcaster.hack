namespace Illuminate\Broadcasting\Broadcasters;

/**
 * Laravel's broadcaster for version 2 of the Ably SDK (PubSubHttpClient).
 * Both SDK versions speak the same REST API, which
 * HackCompat\Broadcasting\Ably covers, so it behaves as AblyBroadcaster;
 * the "ably" driver uses it, as Laravel's does when the version 2 SDK is
 * installed.
 */
final class Ably2Broadcaster extends AblyBroadcaster {}
