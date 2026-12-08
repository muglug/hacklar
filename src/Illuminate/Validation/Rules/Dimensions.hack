namespace Illuminate\Validation\Rules;

use namespace HH\Lib\{Str, Vec};

// A dimensions constraint value: a number, or a string such as "3/2".
case type DimensionsValue = num | string;

// Laravel's Illuminate\Validation\Rules\Dimensions, made by
// Rule::dimensions().
final class Dimensions implements \HackCompat\Validation\StringableRule {
    use \Illuminate\Support\Traits\Conditionable;

    // Create a new dimensions rule instance.
    public function __construct(
        protected dict<string, DimensionsValue> $constraints = dict[],
    ) {}

    // Set the "width" constraint.
    public function width(DimensionsValue $value): this {
        $this->constraints['width'] = $value;

        return $this;
    }

    // Set the "height" constraint.
    public function height(DimensionsValue $value): this {
        $this->constraints['height'] = $value;

        return $this;
    }

    // Set the "min width" constraint.
    public function minWidth(DimensionsValue $value): this {
        $this->constraints['min_width'] = $value;

        return $this;
    }

    // Set the "min height" constraint.
    public function minHeight(DimensionsValue $value): this {
        $this->constraints['min_height'] = $value;

        return $this;
    }

    // Set the "max width" constraint.
    public function maxWidth(DimensionsValue $value): this {
        $this->constraints['max_width'] = $value;

        return $this;
    }

    // Set the "max height" constraint.
    public function maxHeight(DimensionsValue $value): this {
        $this->constraints['max_height'] = $value;

        return $this;
    }

    // Set the "ratio" constraint.
    public function ratio(DimensionsValue $value): this {
        $this->constraints['ratio'] = $value;

        return $this;
    }

    // Set the minimum aspect ratio.
    public function minRatio(DimensionsValue $value): this {
        $this->constraints['min_ratio'] = $value;

        return $this;
    }

    // Set the maximum aspect ratio.
    public function maxRatio(DimensionsValue $value): this {
        $this->constraints['max_ratio'] = $value;

        return $this;
    }

    // Set the aspect ratio range.
    public function ratioBetween(
        DimensionsValue $min,
        DimensionsValue $max,
    ): this {
        $this->constraints['min_ratio'] = $min;
        $this->constraints['max_ratio'] = $max;

        return $this;
    }

    // Convert the rule to a validation string.
    public function __toString(): string {
        return 'dimensions:'.
            Str\join(
                Vec\map_with_key(
                    $this->constraints,
                    ($key, $value) ==> $key.'='.(string)$value,
                ),
                ',',
            );
    }
}
