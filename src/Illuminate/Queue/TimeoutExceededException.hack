namespace Illuminate\Queue;

// Thrown when a job runs past its timeout.
final class TimeoutExceededException extends MaxAttemptsExceededException {
    // Create a new instance for the timed out job.
    <<__Override>>
    public static function forJob(
        \Illuminate\Contracts\Queue\Job $job,
    ): TimeoutExceededException {
        $e =
            new TimeoutExceededException($job->resolveName().' has timed out.');
        $e->job = $job;
        return $e;
    }
}
