namespace Illuminate\Queue\Attributes;

// Deletes a job class's job, instead of failing it, when its models are gone.
final class DeleteWhenMissingModels implements \HH\ClassAttribute {}
