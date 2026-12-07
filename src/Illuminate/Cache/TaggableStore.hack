namespace Illuminate\Cache;

// Laravel's tags() takes an array or the names as arguments.
case type TagNames = string | vec<string>;

abstract class TaggableStore implements \Illuminate\Contracts\Cache\Store {
    // A cache whose items are namespaced by the given tags.
    public function tags(TagNames $names, string ...$more): TaggedCache {
        return new TaggedCache(
            $this,
            new TagSet($this, self::tagNames($names, $more)),
        );
    }

    public static function tagNames(
        TagNames $names,
        vec<string> $more,
    ): vec<string> {
        return
            $names is string ? \HH\Lib\Vec\concat(vec[$names], $more) : $names;
    }
}
