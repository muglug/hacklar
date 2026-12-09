namespace Illuminate\Database\Eloquent\Relations\Concerns;

use type HH\EnumClass\Label;
use type Illuminate\Database\Eloquent\{Builder, OneOfManyAggregate};
use type Illuminate\Database\Eloquent\Relations\HasOneOrMany;
use type Hacklar\{Column, Direction};
use type HackCompat\{Scalar};

trait CanBeOneOfMany<
    TFields,
    TModel,
    TRelations,
    TParent,
    TQuery as Builder<TFields, TModel, TRelations>,
    TKey as ?arraykey,
    TCreate,
> {
    require extends HasOneOrMany<
        TFields,
        TModel,
        TRelations,
        TParent,
        TQuery,
        TKey,
        TCreate,
        ?TModel,
    >;

    private bool $isOneOfMany = false;
    private ?string $oneOfManyRelationName = null;

    // Whether a one-of-many rank selects the related model.
    public function isOneOfMany(): bool {
        return $this->isOneOfMany;
    }

    public function ofMany<TValue as Scalar>(
        Label<TFields, Column<TValue>> $column,
        Direction $direction = Direction::DESC,
        ?string $relation = null,
    ): this {
        return $this->rankOfMany($column, $direction, null, $relation);
    }

    public function ofManyColumns(
        vec<OneOfManyAggregate<TFields>> $columns,
        ?(function(TQuery): mixed) $candidates = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?string $relation = null,
    ): this {
        $this->isOneOfMany = true;
        $this->nameOneOfMany($relation);
        $this->query->whereOneOfManyColumns(
            $this->foreignKey,
            $this->parentKeys(),
            $columns,
            $this->oneOfManyCandidateConstraint(),
            $candidates,
        );
        return $this;
    }

    public function latestOfMany<TValue as Scalar>(
        ?Label<TFields, Column<TValue>> $column = null,
        ?string $relation = null,
    ): this {
        return $this->rankOfMany($column, Direction::DESC, null, $relation);
    }

    public function oldestOfMany<TValue as Scalar>(
        ?Label<TFields, Column<TValue>> $column = null,
        ?string $relation = null,
    ): this {
        return $this->rankOfMany(
            $column,
            Direction::ASC,
            Direction::DESC,
            $relation,
        );
    }

    private function rankOfMany<TValue as Scalar>(
        ?Label<TFields, Column<TValue>> $column,
        Direction $direction,
        ?Direction $tieDirection,
        ?string $relation,
    ): this {
        $this->isOneOfMany = true;
        $this->nameOneOfMany($relation);
        $this->query->whereOneOfMany(
            $this->foreignKey,
            $column,
            $direction,
            $this->parentKeys(),
            $tieDirection,
            $this->oneOfManyCandidateConstraint(),
        );
        return $this;
    }

    // Laravel's getRelationName: the name the one-of-many relation was
    // given, or the guessed one.
    public function getRelationName(): ?string {
        return $this->oneOfManyRelationName;
    }

    // As Laravel's ofMany(): an explicit name as given, else the guess with
    // the default alias.
    private function nameOneOfMany(?string $relation): void {
        $this->oneOfManyRelationName = $relation ??
            $this->getDefaultOneOfManyJoinAlias($this->guessRelationship());
    }

    // Laravel's guessRelationship reads the calling relation method's name
    // from the backtrace, and falls back to the related table inside a
    // closure. Hack has no such reflection, so this is the fallback; the
    // generated relations pass their method name to ofMany().
    protected function guessRelationship(): string {
        return $this->relatedTable();
    }

    // Laravel's getDefaultOneOfManyJoinAlias: the relation name, suffixed
    // when it is the related table's own name.
    protected function getDefaultOneOfManyJoinAlias(string $relation): string {
        return $relation === $this->relatedTable()
            ? $relation.'_of_many'
            : $relation;
    }

    // Laravel's qualifyRelatedColumn: the column qualified with the related
    // table unless it already names a table.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function qualifyRelatedColumn(string $column): string {
        return \HH\Lib\Str\contains($column, '.')
            ? $column
            : $this->relatedTable().'.'.$column;
    }

    private function parentKeys(): vec<TKey> {
        $key = $this->getParentKey();
        return $key is null ? vec[] : vec[$key];
    }
}
