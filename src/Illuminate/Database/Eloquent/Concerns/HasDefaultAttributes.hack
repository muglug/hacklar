namespace Illuminate\Database\Eloquent\Concerns;

// A model using this trait starts with the attribute values its defaults()
// returns; Model checks for the trait when it is constructed.
trait HasDefaultAttributes {
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function defaults(): dict<string, \HackCompat\Scalar> {
        return dict[];
    }
}
