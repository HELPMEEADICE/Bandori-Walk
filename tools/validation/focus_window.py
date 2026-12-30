"""Short-lived external window for the opt-in Godot focus regression test."""
import tkinter as tk

root = tk.Tk()
root.title("Bandori Walk – focus test")
root.geometry("320x85")
tk.Label(root, text="Checking window focus…").pack(expand=True)
root.after(80, root.focus_force)
root.after(950, root.destroy)
root.mainloop()
