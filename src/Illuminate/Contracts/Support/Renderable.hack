namespace Illuminate\Contracts\Support;

// Laravel's Renderable. Rendering may wait on I/O (an XHP tree renders
// asynchronously), so render() is async.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's contract for renderable objects. */
interface Renderable {
    // Get the evaluated contents of the object.
    public function render(): Awaitable<string>;
}
