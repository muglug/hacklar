namespace Illuminate\Contracts\Queue;

/**
 * Laravel's marker for a job whose payload should be encrypted. A Hack
 * job's payload is the string its JobPayload encodes, so a job that needs
 * encryption encrypts in its encoder; the queue does not read this marker.
 */
/* HAKANA_IGNORE[UnusedInterface] Laravel's marker, for application classes. */
interface ShouldBeEncrypted {}
