namespace Illuminate\Console\View\Components;

final class Ask extends Component {
    public function render(
        string $question,
        ?string $default = null,
        bool $multiline = false,
    ): Awaitable<string> {
        return $this->usingQuestionHelper(
            () ==> $this->output->ask($question, $default, null, $multiline),
        );
    }
}
