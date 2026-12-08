namespace Illuminate\Contracts\Support;

// Laravel's contract for values that escape their HTML when cast to a
// string.
interface CanBeEscapedWhenCastToString {
    // Indicate that the object's string representation should be escaped
    // when __toString is invoked.
    public function escapeWhenCastingToString(bool $escape = true): this;
}
