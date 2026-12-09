namespace Illuminate\Database\Eloquent;

// Laravel's BroadcastsEventsAfterCommit: BroadcastsEvents, broadcasting
// after the model's transaction commits.
trait BroadcastsEventsAfterCommit<
    TFields,
    TInsert,
    TUpdate,
    TModel as \HackCompat\Database\BroadcastableModel,
    TRelations,
> {
    use BroadcastsEvents<TFields, TInsert, TUpdate, TModel, TRelations>;

    <<__Override>>
    public function broadcastAfterCommit(): bool {
        return true;
    }
}
