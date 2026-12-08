namespace Illuminate\Queue;

// Thrown when a job has been attempted more times than its policy allows.
class MaxAttemptsExceededException extends \RuntimeException {
    // The job instance.
    public ?\Illuminate\Contracts\Queue\Job $job = null;

    // Create a new instance for the job.
    public static function forJob(
        \Illuminate\Contracts\Queue\Job $job,
    ): MaxAttemptsExceededException {
        $e = new MaxAttemptsExceededException(
            $job->resolveName().' has been attempted too many times.',
        );
        $e->job = $job;
        return $e;
    }
}
