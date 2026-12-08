namespace Illuminate\Http\Resources;

/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's MergeValue can be extended. */
class MergeValue {
    // The data to be merged.
    public KeyedContainer<arraykey, mixed> $data;

    // Takes a collection, a JSON-serializable value that serializes to an
    // array, or an array.
    public function __construct(mixed $data) {
        if ($data is \Illuminate\Support\Collection<_, _>) {
            $data = $data->all();
        } else if ($data is \JsonSerializable) {
            $data = $data->jsonSerialize();
        }
        invariant(
            $data is KeyedContainer<_, _>,
            'Merged values must be arrays, collections or JSON-serializable arrays',
        );
        $this->data = $data;
    }
}
