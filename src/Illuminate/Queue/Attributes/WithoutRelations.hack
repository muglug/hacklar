namespace Illuminate\Queue\Attributes;

/**
 * Laravel's marker that a job class's models are queued without their
 * loaded relations. Hack jobs store models by key through JobModel, which
 * never queues relations, so the marker changes nothing.
 */
final class WithoutRelations implements \HH\ClassAttribute {}
