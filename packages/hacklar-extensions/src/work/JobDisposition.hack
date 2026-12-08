namespace Hacklar;

enum JobDisposition: string {
    COMPLETED = 'completed';
    SKIPPED = 'skipped';
    SUSPENDED = 'suspended';
    POSTPONED = 'postponed';
    FAILED = 'failed';
}
