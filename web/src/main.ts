import { mount } from 'svelte'
import './styles/global.css'
import './styles/shell.css'
import './styles/settings.css'
import App from './App.svelte'

mount(App, { target: document.getElementById('app')! })
