namespace Illuminate\Database\Eloquent\Relations;

use namespace HH\Lib\Vec;

final class MorphTo<TChild, TTarget, TKey as arraykey, TConstraints> {
    private vec<TConstraints> $constraints = vec[];

    public function __construct(
        private TChild $child,
        private string $relationName,
        private string $morphType,
        private string $foreignKey,
        private dict<string, string> $ownerKeys,
        private (function(): (?string, ?TKey)) $reference,
        private (function(
            string,
            TKey,
            vec<TConstraints>,
        ): Awaitable<?TTarget>) $find,
        private ?(function(TTarget): void) $assign,
        private ?(function(): void) $clear,
    ) {}

    public function getParent(): TChild {
        return $this->child;
    }

    public function getChild(): TChild {
        return $this->getParent();
    }

    public function getRelationName(): string {
        return $this->relationName;
    }

    public function getMorphType(): string {
        return $this->morphType;
    }

    public function getForeignKeyName(): string {
        return $this->foreignKey;
    }

    public function getOwnerKeyName(): ?string {
        list($type, $_key) = ($this->reference)();
        return $type is null ? null : $this->ownerKey($type);
    }

    public function getParentKey(): ?TKey {
        list($_type, $key) = ($this->reference)();
        return $key;
    }

    private function ownerKey(string $type): string {
        $key = $this->ownerKeys[$type] ?? null;
        invariant($key is nonnull, 'Unknown morph type %s', $type);
        return $key;
    }

    public function constrain(TConstraints $constraints): this {
        $this->constraints[] = $constraints;
        return $this;
    }

    public async function getResults(): Awaitable<?TTarget> {
        list($type, $key) = ($this->reference)();
        if ($type is null && $key is null) return null;
        invariant(
            $type is nonnull && $key is nonnull,
            'Incomplete polymorphic key',
        );
        return await (
            $this->find
        )($type, $key, Vec\reverse($this->constraints));
    }

    public function associate(TTarget $target): TChild {
        $assign = $this->assign;
        if ($assign is null)
            throw new \LogicException('This polymorphic relation is read-only');
        $assign($target);
        return $this->child;
    }

    public function dissociate(): TChild {
        $clear = $this->clear;
        if ($clear is null)
            throw new \LogicException(
                'This polymorphic relation cannot be cleared',
            );
        $clear();
        return $this->child;
    }

    public function disassociate(): TChild {
        return $this->dissociate();
    }
}
