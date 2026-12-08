namespace Illuminate\Console\View\Components;

// Asks through OutputStyle's prompt. OutputStyle has no line editor, so
// the completion choices are accepted but not offered; Laravel's callable
// choices are not ported.
final class AskWithCompletion extends Component {
    public function render(
        string $question,
        /* HAKANA_IGNORE[UnusedParameter] Completion needs a line editor. */
        vec<string> $choices,
        ?string $default = null,
    ): Awaitable<string> {
        return $this->usingQuestionHelper(
            () ==> $this->output->ask($question, $default),
        );
    }
}
