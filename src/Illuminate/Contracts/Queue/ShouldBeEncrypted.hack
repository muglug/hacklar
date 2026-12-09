namespace Illuminate\Contracts\Queue;

/**
 * Laravel's marker for a job whose payload should be encrypted. A Codable
 * job's generated codec (bin/job-codecs) seals its command with the
 * application key when the job class implements this marker.
 */
/* HAKANA_IGNORE[UnusedInterface] Laravel's marker, for application classes. */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's marker. */
interface ShouldBeEncrypted {}
