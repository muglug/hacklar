namespace HackCompat\Database;

// The soft-delete calls MorphTo buffers and replays on each target's query,
// standing in for the method names Laravel's macro buffer records.
enum MorphToMacro: string {
    WITH_TRASHED = 'withTrashed';
    WITHOUT_TRASHED = 'withoutTrashed';
    ONLY_TRASHED = 'onlyTrashed';
}
