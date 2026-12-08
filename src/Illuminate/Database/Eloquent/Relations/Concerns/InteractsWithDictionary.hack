namespace Illuminate\Database\Eloquent\Relations\Concerns;

trait InteractsWithDictionary {
    /**
     * A dictionary key for a model attribute. Laravel converts backed enums
     * and stringable objects; Hack enums are already array keys, so only
     * scalars and stringish objects are accepted here.
     */
    protected function getDictionaryKey(mixed $attribute): arraykey {
        if ($attribute is arraykey) return $attribute;
        if ($attribute is bool) return $attribute ? 1 : 0;
        if ($attribute is float) return (string)$attribute;
        if ($attribute is \StringishObject) return $attribute->__toString();
        throw new \InvalidArgumentException(
            'Model attribute value is an object but does not have a __toString method.',
        );
    }
}
