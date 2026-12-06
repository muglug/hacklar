namespace Illuminate\Database\Eloquent\Concerns;

use namespace HH\Lib\{C, Vec};

case type VisibilityAttributes = string | vec<string>;
case type VisibilityCondition<T> = bool | (function(T): bool);

trait HidesAttributes {
    const vec<string> HIDDEN = vec[];
    const vec<string> VISIBLE = vec[];

    protected vec<string> $hidden = vec[];
    protected vec<string> $visible = vec[];

    public function initializeHidesAttributes()[write_props]: void {
        $this->hidden = vec(keyset(Vec\concat($this->hidden, static::HIDDEN)));
        $this->visible =
            vec(keyset(Vec\concat($this->visible, static::VISIBLE)));
    }

    public function getHidden()[]: vec<string> {
        return $this->hidden;
    }

    public function setHidden(vec<string> $hidden)[write_props]: this {
        $this->hidden = $hidden;
        return $this;
    }

    public function mergeHidden(vec<string> $hidden)[write_props]: this {
        if (C\is_empty($hidden)) return $this;
        return
            $this->setHidden(vec(keyset(Vec\concat($this->hidden, $hidden))));
    }

    public function getVisible()[]: vec<string> {
        return $this->visible;
    }

    public function setVisible(vec<string> $visible)[write_props]: this {
        $this->visible = $visible;
        return $this;
    }

    public function mergeVisible(vec<string> $visible)[write_props]: this {
        if (C\is_empty($visible)) return $this;
        return $this->setVisible(
            vec(keyset(Vec\concat($this->visible, $visible))),
        );
    }

    public function makeVisible(
        VisibilityAttributes $attributes,
        string ...$more
    )[write_props]: this {
        $names = $attributes is string
            ? Vec\concat(vec[$attributes], $more)
            : $attributes;
        $this->hidden = Vec\diff($this->hidden, $names);
        if (!C\is_empty($this->visible)) $this->mergeVisible($names);
        return $this;
    }

    public function makeVisibleIf(
        VisibilityCondition<this> $condition,
        VisibilityAttributes $attributes,
    ): this {
        return ($condition is bool ? $condition : $condition($this))
            ? $this->makeVisible($attributes)
            : $this;
    }

    public function makeHidden(
        VisibilityAttributes $attributes,
        string ...$more
    )[write_props]: this {
        $names = $attributes is string
            ? Vec\concat(vec[$attributes], $more)
            : $attributes;
        return $this->mergeHidden($names);
    }

    public function makeHiddenIf(
        VisibilityCondition<this> $condition,
        VisibilityAttributes $attributes,
    ): this {
        return ($condition is bool ? $condition : $condition($this))
            ? $this->makeHidden($attributes)
            : $this;
    }
}
