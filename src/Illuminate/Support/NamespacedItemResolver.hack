namespace Illuminate\Support;

use namespace HH\Lib\{C, Str, Vec};

/**
 * Laravel's Illuminate\Support\NamespacedItemResolver: parses
 * "namespace::group.item" keys into [namespace, group, item].
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel extends it, as the translation file loader does. */
class NamespacedItemResolver {
    // A cache of the parsed items.
    protected dict<string, vec<?string>> $parsed = dict[];

    // Parse a key into namespace, group, and item.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function parseKey(string $key): vec<?string> {
        // If we've already parsed the given key, we'll return the cached version we
        // already have, as this will save us some processing. We cache off every
        // key we parse so we can quickly return it on all subsequent requests.
        $cached = $this->parsed[$key] ?? null;
        if ($cached is nonnull) {
            return $cached;
        }

        // If the key does not contain a double colon, it means the key is not in a
        // namespace, and is just a regular configuration item. Namespaces are a
        // tool for organizing configuration items for things such as modules.
        if (!Str\contains($key, '::')) {
            $segments = Str\split($key, '.');

            $parsed = $this->parseBasicSegments($segments);
        } else {
            $parsed = $this->parseNamespacedSegments($key);
        }

        // Once we have the parsed array of this key's elements, such as its groups
        // and namespace, we will cache each array inside a simple list that has
        // the key and the parsed array for quick look-ups for later requests.
        $this->parsed[$key] = $parsed;
        return $parsed;
    }

    // Parse an array of basic segments.
    protected function parseBasicSegments(vec<string> $segments): vec<?string> {
        // The first segment in a basic array will always be the group, so we can go
        // ahead and grab that segment. If there is only one total segment we are
        // just pulling an entire group out of the array and not a single item.
        $group = $segments[0];

        // If there is more than one segment in this group, it means we are pulling
        // a specific item out of a group and will need to return this item name
        // as well as the group so we know which item to pull from the arrays.
        $item = C\count($segments) === 1
            ? null
            : Str\join(Vec\drop($segments, 1), '.');

        return vec[null, $group, $item];
    }

    // Parse an array of namespaced segments.
    protected function parseNamespacedSegments(string $key): vec<?string> {
        $parts = Str\split($key, '::');
        $namespace = $parts[0];
        $item = $parts[1];

        // First we'll just explode the first segment to get the namespace and group
        // since the item should be in the remaining segments. Once we have these
        // two pieces of data we can proceed with parsing out the item's value.
        $itemSegments = Str\split($item, '.');

        $groupAndItem = Vec\drop($this->parseBasicSegments($itemSegments), 1);

        return Vec\concat(vec[$namespace], $groupAndItem);
    }

    // Set the parsed value of a key.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setParsedKey(string $key, vec<?string> $parsed): void {
        $this->parsed[$key] = $parsed;
    }

    // Flush the cache of parsed keys.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function flushParsedKeys(): void {
        $this->parsed = dict[];
    }
}
