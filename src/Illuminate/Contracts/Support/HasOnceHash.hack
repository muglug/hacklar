namespace Illuminate\Contracts\Support;

// Laravel's contract for an object that Onceable identifies by a hash
// rather than by object identity.
interface HasOnceHash {
    // Compute the hash that should be used to represent the object when
    // given to a function using "once".
    public function onceHash(): string;
}
