namespace Illuminate\Database\Eloquent;

use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Database\RecordsNotFoundException;

case type MissingModelIds = arraykey | vec<arraykey>;

final class ModelNotFoundException extends RecordsNotFoundException {
    private ?classname<mixed> $model = null;
    private vec<arraykey> $ids = vec[];

    public function setModel(
        classname<mixed> $model,
        MissingModelIds $ids = vec[],
    ): this {
        $this->model = $model;
        $this->ids = $ids is arraykey ? vec[$ids] : $ids;

        $this->message = 'No query results for model ['.$model.']';
        $this->message .= C\is_empty($this->ids)
            ? '.'
            : ' '.Str\join(Vec\map($this->ids, $id ==> (string)$id), ', ');
        return $this;
    }

    public function getModel(): ?classname<mixed> {
        return $this->model;
    }

    public function getIds(): vec<arraykey> {
        return $this->ids;
    }
}
