import * as vscode from 'vscode';

export function activate(context: vscode.ExtensionContext) {
  const disposable = vscode.commands.registerCommand(
    'omogi-vscode.showQuiz',
    () => {
      vscode.window.showInformationMessage('Omogi 퀴즈가 준비되었습니다.');
    }
  );

  context.subscriptions.push(disposable);
}

export function deactivate() {}
