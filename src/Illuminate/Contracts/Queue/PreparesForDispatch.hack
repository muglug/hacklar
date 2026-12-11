namespace Illuminate\Contracts\Queue;

// A job that prepares itself before it is dispatched. Laravel's method
// returns bool|void, where false aborts the dispatch; Hack has no
// bool|void, so the method returns true to dispatch.
interface PreparesForDispatch {
    // Run preparation logic before dispatch. Return false to abort.
    public function prepareForDispatch(): bool;
}
