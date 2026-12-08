namespace Illuminate\Console\Scheduling;

enum ScheduledTaskSkipReason: string {
    ConditionNotMet = 'condition_not_met';
    Paused = 'paused';
    RanOnAnotherServer = 'ran_on_another_server';
}
