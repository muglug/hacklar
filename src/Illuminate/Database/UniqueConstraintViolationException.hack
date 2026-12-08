namespace Illuminate\Database;

final class UniqueConstraintViolationException extends QueryException {
    public ?string $index = null;
    public vec<string> $columns = vec[];

    public function setIndex(?string $index): this {
        $this->index = $index;
        return $this;
    }

    public function setColumns(vec<string> $columns): this {
        $this->columns = $columns;
        return $this;
    }
}
