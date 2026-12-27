// The program behind the small apps that Dock Sorter makes.
// A divider has no target, so it just quits. An app in a folder opens the real app:
// Resources/target holds its path and, on the next line, its bundle identifier.
#include <mach-o/dyld.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

int main(void) {
    char path[4096];
    uint32_t size = sizeof path;
    if (_NSGetExecutablePath(path, &size) != 0) return 1;
    char *end = strstr(path, "/MacOS/");
    if (!end || (size_t)(end - path) + sizeof "/Resources/target" > sizeof path) return 1;
    strcpy(end, "/Resources/target");

    FILE *file = fopen(path, "r");
    if (!file) return 0;
    char target[4096] = "", identifier[512] = "";
    if (fgets(target, sizeof target, file)) target[strcspn(target, "\n")] = 0;
    if (fgets(identifier, sizeof identifier, file)) identifier[strcspn(identifier, "\n")] = 0;
    fclose(file);

    if (access(target, F_OK) == 0) execl("/usr/bin/open", "open", target, (char *)NULL);
    // The app has moved.
    if (*identifier) execl("/usr/bin/open", "open", "-b", identifier, (char *)NULL);
    return 1;
}
