namespace Illuminate\Database\Eloquent;

use namespace HH\Lib\Str;
use type HackCompat\Database\EloquentModel;
use type Illuminate\Contracts\Queue\EntityNotFoundException;

/**
 * Laravel's QueueEntityResolver: finds a queued model by class and key.
 * Laravel constructs the class from its name; here the resolver is given
 * the model classes it may resolve, and finds the model on the resolver's
 * connection (Model::setConnectionResolver) by refreshing a keyed
 * instance.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class QueueEntityResolver
    implements \Illuminate\Contracts\Queue\EntityResolver {
    private dict<string, class<EloquentModel>> $models = dict[];

    public function __construct(vec<class<EloquentModel>> $models = vec[]) {
        foreach ($models as $model)
            $this->models[\HH\class_to_classname($model)] = $model;
    }

    public async function resolve(
        string $type,
        arraykey $id,
    ): Awaitable<EloquentModel> {
        $class = $this->models[Str\strip_prefix($type, '\\')] ?? null;
        if ($class is null) throw new EntityNotFoundException($type, $id);
        $model = $class::newModelOn(Model::resolveConnection());
        if ($model->getKeyType() === 'int' && $id is string) {
            $key = Str\to_int($id);
            if ($key is null) throw new EntityNotFoundException($type, $id);
            $id = $key;
        }
        $instance = await $model
            ->newInstance(dict[$model->getKeyName() => $id], true)
            ->fresh();
        if ($instance is null) throw new EntityNotFoundException($type, $id);
        return $instance;
    }
}
