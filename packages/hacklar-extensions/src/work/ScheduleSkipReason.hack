namespace Hacklar;

enum ScheduleSkipReason: string {
    PREDICATE = 'predicate';
    CLAIMED = 'claimed';
    OVERLAP = 'overlap';
}
