namespace Illuminate\Queue\Attributes;

/**
 * Laravel's marker that counts a worker crash as one of a job's exceptions.
 * A Hack worker settles each claimed job, so a job lost to a crash is
 * retried when its reservation expires and is not counted; the attribute
 * is accepted but changes nothing.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class CountCrashesAsExceptions implements \HH\ClassAttribute {}
