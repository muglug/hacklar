namespace Hacklar;

final class ScheduleTickReport {
    public vec<string> $ran = vec[];
    public vec<\Hacklar\ScheduleResult> $results = vec[];
    public vec<\Hacklar\ScheduleFailure> $failures = vec[];
    public bool $hasDueSubMinute = false;
}
