#include <stdio.h>
#include <unistd.h>
#include <sys/syscall.h>
#include <errno.h>
#include <string.h>

#define __NR_lab_hello 453

int main(void)
{
    int input = 21;

    printf("Calling lab_hello(%d)...\n", input);

    errno = 0;
    long result = syscall(__NR_lab_hello, input);

    if (result == -1 && errno != 0) {
        printf("Syscall failed: %s\n", strerror(errno));
        return 1;
    }

    printf("Returned value: %ld\n", result);

    if (result == 42) {
        printf("SUCCESS: lab_hello works!\n");
        return 0;
    }

    printf("FAILURE: unexpected result\n");
    return 1;
}