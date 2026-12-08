namespace Illuminate\Queue;

/**
 * Laravel's SerializesModels. Laravel's __serialize() and __unserialize()
 * walk the job's properties by reflection and swap models for
 * ModelIdentifiers; HHVM's serialize() never calls those hooks, and Hack
 * has no typed way to set a property by name. A job using this trait
 * stores its models explicitly with getSerializedPropertyValue() and
 * restores them with getRestoredPropertyValue() and the model's generated
 * jobModel(), or declares a Hacklar\JobPayload for the queue to do both.
 */
trait SerializesModels {
    use SerializesAndRestoresModelIdentifiers;
}
