namespace Laravel\Slack;

enum Response: string as string {
    REPLIED = 'reply';
    UPDATED = 'update';
    DELETED = 'delete';
}
