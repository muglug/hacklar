namespace Laravel\Inertia;

enum LiveChannelType: string as string {
    PUBLIC = 'public';
    PRIVATE = 'private';
    PRESENCE = 'presence';
    ENCRYPTED_PRIVATE = 'encrypted-private';
}
