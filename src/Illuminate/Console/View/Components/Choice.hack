namespace Illuminate\Console\View\Components;

// Asks for one of the choices through OutputStyle's prompt, which accepts
// a listed value and asks again otherwise. Laravel's $attempts limit and
// $multiple flag are not ported; OutputStyle::multiSelect() covers
// multiple answers.
final class Choice extends Component {
    public function render(
        string $question,
        vec<string> $choices,
        ?string $default = null,
    ): Awaitable<string> {
        return $this->usingQuestionHelper(
            () ==> $this->output->choice($question, $choices, $default),
        );
    }
}
