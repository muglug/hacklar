namespace Illuminate\Testing\Console;

use namespace HH\Lib\{C, IO, Vec};
use type HH\Lib\Ref;
use type Illuminate\Console\{OutputStyle, QuestionAnswer};
use type Illuminate\Testing\Assert as PHPUnit;

// An expected choice question's options, and the options offered.
type ExpectedChoice = shape(
    'expected' => vec<string>,
    'strict' => bool,
    ?'actual' => ?vec<string>,
);

/**
 * Laravel's FakeOutputStyle: answers the expected questions in order and
 * records the choices offered. Commands get a copy of the output style
 * for their verbosity, so the expectations are shared through Refs.
 */
final class FakeOutputStyle extends OutputStyle {
    protected Ref<vec<(string, QuestionAnswer)>> $questions;
    protected Ref<dict<string, vec<string>>> $asked;
    protected Ref<?string> $failure;

    public function __construct(
        FakeBufferedOutput $output,
        vec<(string, QuestionAnswer)> $questions = vec[],
        protected dict<string, ExpectedChoice> $choices = dict[],
    ) {
        parent::__construct(new IO\MemoryHandle(''), $output, $output, true);
        $this->questions = new Ref($questions);
        $this->asked = new Ref(dict[]);
        $this->failure = new Ref(null);
    }

    // Answer the next expected question.
    <<__Override>>
    protected function askQuestion(
        string $question,
        vec<string> $choices = vec[],
    ): QuestionAnswer {
        foreach ($this->questions->value as $i => list($expected, $answer)) {
            if ($question !== $expected) continue;
            if ($i !== 0)
                $this->fail(
                    'Question "'.
                    $question.
                    '" was asked before "'.
                    $this->questions->value[0][0].
                    '".',
                );
            $this->questions->value = Vec\drop($this->questions->value, 1);
            $this->asked->value[$expected] = $choices;
            return $answer;
        }
        $this->fail('Unexpected question "'.$question.'" was asked.');
    }

    private function fail(string $message): noreturn {
        $failure = $this->failure->value ?? $message;
        $this->failure->value = $failure;
        PHPUnit::fail($failure);
    }

    // The message for the first unmet question expectation.
    public function failure(): ?string {
        $failure = $this->failure->value;
        if ($failure is nonnull) return $failure;
        if (!C\is_empty($this->questions->value))
            return
                'Question "'.$this->questions->value[0][0].'" was not asked.';
        return null;
    }

    // The expected choices with the choices that were actually offered.
    public function choices(): dict<string, ExpectedChoice> {
        $choices = $this->choices;
        foreach ($choices as $text => $choice) {
            $choice['actual'] = $this->asked->value[$text] ?? null;
            $choices[$text] = $choice;
        }
        return $choices;
    }

    // The buffered output the command writes to.
    public function getBufferedOutput(): FakeBufferedOutput {
        return $this->getOutput() as FakeBufferedOutput;
    }
}
