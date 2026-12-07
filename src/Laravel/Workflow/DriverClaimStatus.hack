namespace Laravel\Workflow;

enum DriverClaimStatus: string {
    CLAIMED = 'claimed';
    BUSY = 'busy';
    STALE = 'stale';
}
