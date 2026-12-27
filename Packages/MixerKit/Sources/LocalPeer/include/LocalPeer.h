#pragma once
#include <stdbool.h>
int mm_listen(const char *path);
int mm_connect(const char *path);
bool mm_verify(int fd, const char *executable);
#include <sys/types.h>
char *mm_executable(pid_t pid);
