namespace Laravel\Workflow;

enum WorkflowResumeStatus: string {
    NOT_FOUND = 'not_found';
    QUEUED = 'queued';
    DUE = 'due';
}
