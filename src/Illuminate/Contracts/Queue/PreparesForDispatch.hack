namespace Illuminate\Contracts\Queue;

// A job that prepares itself before it is dispatched.
/* HAKANA_IGNORE[UnusedInterface] Laravel API. */
interface PreparesForDispatch {
    // Prepare the job for dispatch.
    public function prepareForDispatch(): void;
}
