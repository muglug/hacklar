namespace HackCompat\Queue;

/**
 * Marks a final class whose constructor-promoted parameters bin/job-codecs
 * turns into a generated codec trait: a queued job (one that also
 * implements Illuminate\Contracts\Queue\ShouldQueue) or a value object a
 * job carries. Laravel serializes the job object with serialize(); HHVM's
 * unserialize() rebuilds any class an attacker names, checks no property
 * types and never calls __serialize(), so a codable class is stored as
 * typed JSON instead and rebuilt by calling its constructor. The class
 * uses its generated trait, which adds toJobData(), fromJobData() and, for
 * jobs, jobCodec() and toQueuedCommand().
 */
/* HAKANA_IGNORE[UnusedInterface] Application job classes implement it. */
interface Codable {}
