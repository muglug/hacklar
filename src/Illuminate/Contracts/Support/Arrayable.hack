namespace Illuminate\Contracts\Support;

interface Arrayable<+TKey as arraykey, +TValue> {
    public function toArray(): dict<TKey, TValue>;
}
