namespace Illuminate\Database\Eloquent;

use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Database\RecordsNotFoundException;

case type MissingModelId = int | float | string;
case type MissingModelIds = MissingModelId | vec<MissingModelId>;

final class ModelNotFoundException extends RecordsNotFoundException {
    private ?classname<mixed> $model = null;
    private vec<MissingModelId> $ids = vec[];

    public function setModel(
        classname<mixed> $model,
        MissingModelIds $ids = vec[],
    ): this {
        $this->model = $model;
        $this->ids = $ids is vec<_> ? $ids : vec[$ids];

        $this->message = 'No query results for model ['.$model.']';
        $this->message .= C\is_empty($this->ids)
            ? '.'
            : ' '.Str\join(Vec\map($this->ids, $id ==> (string)$id), ', ');
        return $this;
    }

    public function getModel(): ?classname<mixed> {
        return $this->model;
    }

    public function getIds(): vec<MissingModelId> {
        return $this->ids;
    }
}
