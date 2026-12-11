namespace Illuminate\Http\Concerns;

use namespace HH\Lib\{Dict, Str};

// Laravel's CanBePrecognitive: the request's Precognition headers. The
// rules are typed dicts; isPrecognitive() reads the flag that
// Request::acceptPrecognition() sets, where Laravel reads a request
// attribute that its middleware sets.
trait CanBePrecognitive {
    require class \Illuminate\Http\Request;

    // Filter the given array of rules into an array of rules that are
    // included in precognitive headers.
    public function filterPrecognitiveRules<TRule>(
        dict<string, TRule> $rules,
    ): dict<string, TRule> {
        $header = $this->header('Precognition-Validate-Only');
        if ($header is null) return $rules;
        $validateOnly = $header === '' ? vec[] : Str\split($header, ',');
        return Dict\filter_keys(
            $rules,
            $key ==>
                $this->shouldValidatePrecognitiveAttribute($key, $validateOnly),
        );
    }

    // Determine if the given attribute should be validated: whether it
    // matches one of the patterns, where * stands for one dot segment.
    protected function shouldValidatePrecognitiveAttribute(
        string $attribute,
        vec<string> $validateOnly,
    ): bool {
        foreach ($validateOnly as $pattern) {
            $regex = '/^'.
                Str\replace(
                    \preg_quote($pattern, '/') as string,
                    '\\*',
                    '[^.]+',
                ).
                '$/';
            if (\preg_match($regex, $attribute) === 1) return true;
        }
        return false;
    }

    // Determine if the request is attempting to be precognitive.
    public function isAttemptingPrecognition(): bool {
        return $this->header('precognition') === 'true';
    }

    // Determine if the request is precognitive.
    public function isPrecognitive(): bool {
        return $this->precognitive;
    }
}
