namespace Illuminate\Console\View\Components;

final class Confirm extends Component {
    public function render(
        string $question,
        bool $default = false,
    ): Awaitable<bool> {
        return $this->usingQuestionHelper(
            () ==> $this->output->confirm($question, $default),
        );
    }
}
