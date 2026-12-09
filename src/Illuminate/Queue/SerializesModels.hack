namespace Illuminate\Queue;

/**
 * Laravel's SerializesModels. Laravel's __serialize() and __unserialize()
 * walk the job's properties by reflection and swap models for
 * ModelIdentifiers; HHVM's serialize() never calls those hooks, and Hack
 * has no typed way to set a property by name. A job using this trait
 * stores its models explicitly with getSerializedPropertyValue() and
 * restores them with getRestoredPropertyValue() and the model's generated
 * jobModel(), or implements HackCompat\Queue\Codable so its generated codec
 * (bin/job-codecs) does both.
 */
trait SerializesModels {
    use SerializesAndRestoresModelIdentifiers;

    // A property's value, read for serialization. Laravel's __serialize()
    // walks the properties by reflection and reads each through this;
    // HHVM's serialize() never calls __serialize(), so only jobs that
    // serialize themselves call it.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function getPropertyValue(\ReflectionProperty $property): mixed {
        return $property->getValue($this);
    }
}
