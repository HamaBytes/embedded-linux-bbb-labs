/*
 * init.c: the first and only process of the T3 test VM (PID 1).
 *
 * It runs /test_lab_hello, waits for it, then powers the VM off.
 * Why: if PID 1 exits, the kernel panics ("Attempted to kill init").
 *
 * Build (static, the initramfs has no C library):
 *   arm-cortex_a8-linux-gnueabihf-gcc -static -o init init.c
 */
#include <stdio.h>
#include <unistd.h>
#include <sys/reboot.h>
#include <sys/wait.h>

int main(void)
{
    pid_t pid = fork();

    if (pid == 0) {
        char *argv[] = { "/test_lab_hello", NULL };
        execv(argv[0], argv);
        perror("execv /test_lab_hello");
        _exit(127);
    }

    int status = 0;
    if (pid > 0)
        waitpid(pid, &status, 0);
    else
        perror("fork");

    printf("init: test exited with code %d, powering off\n",
           WIFEXITED(status) ? WEXITSTATUS(status) : -1);
    fflush(stdout);
    sync();
    reboot(RB_POWER_OFF);
    return 0;
}
