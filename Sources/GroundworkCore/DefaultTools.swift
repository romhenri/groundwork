extension CustomTool {
    /// Registered on first launch, as an ordinary tool: it can be edited or removed like any other.
    /// Its everyday commands are picked by hand, since `docker --help` only lists the groups they live in.
    public static var docker: CustomTool {
        CustomTool(executable: "docker", name: "Docker", summary: String(localized: "Containers, images and volumes on this Mac."), commands: [
            ToolCommand(arguments: ["ps"], detail: String(localized: "Running containers.")),
            ToolCommand(arguments: ["ps", "-a"], detail: String(localized: "All containers, stopped ones too.")),
            ToolCommand(arguments: ["images"], detail: String(localized: "Downloaded and built images.")),
            ToolCommand(arguments: ["compose", "ls"], detail: String(localized: "Running Compose projects.")),
            ToolCommand(arguments: ["stats", "--no-stream"], detail: String(localized: "CPU and memory used by each container.")),
            ToolCommand(arguments: ["system", "df"], detail: String(localized: "Disk space used by Docker.")),
            ToolCommand(arguments: ["volume", "ls"], detail: String(localized: "Volumes, where containers keep their data.")),
            ToolCommand(arguments: ["logs", "--tail", "100"], detail: String(localized: "Last log lines of a container. Type its name.")),
            ToolCommand(arguments: ["start"], detail: String(localized: "Starts a stopped container. Type its name.")),
            ToolCommand(arguments: ["stop"], detail: String(localized: "Stops a running container. Type its name.")),
            ToolCommand(arguments: ["restart"], detail: String(localized: "Restarts a container. Type its name."), confirms: true),
            ToolCommand(arguments: ["container", "prune", "-f"], detail: String(localized: "Removes every stopped container.")),
            ToolCommand(arguments: ["image", "prune", "-f"], detail: String(localized: "Removes images without a tag that no container uses.")),
        ])
    }
}
